import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'request_id.dart';
import 'session_transport.dart';

SessionTransport createSessionTransport(String baseUrl, {http.Client? client}) =>
    _NativeSessionTransport(baseUrl, client ?? http.Client());

final class _NativeSessionTransport extends http.BaseClient implements SessionTransport {
  _NativeSessionTransport(String baseUrl, this._inner)
    : _base = Uri.tryParse(baseUrl),
      _key = 'crypt.native-session.v1:${baseUrl.replaceFirst(RegExp(r'/+$'), '')}';

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
  );
  static const _cookieName = 'crypt_refresh';
  static const _authPath = '/api/auth';
  static const _routes = {'login', 'refresh', 'logout', 'password/confirm', 'account/delete'};
  static const _endSessionRoutes = {'logout', 'password/confirm', 'account/delete'};
  static final _tokenPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');

  final Uri? _base;
  final String _key;
  final http.Client _inner;
  Future<void> _tail = Future.value();
  _Exchange? _active;

  @override
  http.Client get client => this;

  @override
  Future<T> refresh<T>(Future<T> Function(String refreshId) exchange) => _serialized((state) async {
    final id = state.refreshId ?? requestId();
    await _write(state, refreshId: id);
    return exchange(id);
  });

  @override
  Future<T> changeSession<T>(Future<T> Function() exchange) => _serialized((_) => exchange());

  Future<T> _serialized<T>(Future<T> Function(_Exchange state) exchange) {
    final result = _tail.then((_) async {
      final state = await _read();
      _active = state;
      try {
        final response = await exchange(state);
        await _write(state);
        return response;
      } finally {
        _active = null;
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final operation = _operationFor(request.url);
    final state = _active;
    if (state == null || request.method != 'POST' || operation == null) {
      throw http.ClientException('Unexpected session request');
    }

    request.followRedirects = false;
    request.headers.removeWhere((key, _) => key.toLowerCase() == 'cookie');
    if (state.token case final token? when operation != 'login') {
      request.headers['cookie'] = '$_cookieName=$token';
    }

    final response = await _inner.send(request);
    if (identical(state, _active)) {
      if (response.statusCode == 200 && (operation == 'login' || operation == 'refresh')) {
        try {
          _stageCookie(response, request.url, state);
        } on http.ClientException {
          await response.stream.drain<void>();
          rethrow;
        }
      } else if (_endSessionRoutes.contains(operation) && response.statusCode == 204 ||
          operation == 'refresh' && response.statusCode == 401) {
        state.clear();
      }
    }
    return response;
  }

  String? _operationFor(Uri url) {
    final base = _base;
    if (base == null ||
        !base.hasAuthority ||
        base.userInfo.isNotEmpty ||
        base.hasQuery ||
        base.hasFragment ||
        !_allowedScheme(base) ||
        url.scheme != base.scheme ||
        url.host != base.host ||
        url.port != base.port ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      return null;
    }

    final prefix = '${base.path.replaceFirst(RegExp(r'/$'), '')}$_authPath/';
    if (!url.path.startsWith(prefix)) return null;
    final operation = url.path.substring(prefix.length);
    return _routes.contains(operation) ? operation : null;
  }

  static bool _allowedScheme(Uri url) =>
      url.scheme == 'https' || url.scheme == 'http' && {'127.0.0.1', 'localhost', '::1'}.contains(url.host);

  static void _stageCookie(http.StreamedResponse response, Uri url, _Exchange state) {
    final header = response.headers['set-cookie'];
    if (header == null) throw http.ClientException('Missing session cookie');
    final Cookie cookie;
    try {
      cookie = Cookie.fromSetCookieValue(header);
    } on FormatException {
      throw http.ClientException('Invalid session cookie');
    }
    final age = cookie.maxAge;
    if (cookie.name != _cookieName ||
        !_tokenPattern.hasMatch(cookie.value) ||
        !cookie.httpOnly ||
        cookie.sameSite != SameSite.strict ||
        url.scheme == 'https' && !cookie.secure ||
        cookie.domain != null ||
        cookie.path != _authPath ||
        age == null ||
        age <= 0) {
      throw http.ClientException('Invalid session cookie');
    }
    state.token = cookie.value;
    state.expires = DateTime.now().add(Duration(seconds: age)).millisecondsSinceEpoch;
  }

  Future<_Exchange> _read() async {
    final value = await _storage.read(key: _key);
    if (value != null) {
      try {
        if (jsonDecode(value) case {
          'token': final String? token,
          'expires': final int? expires,
          'id': final String? id,
        }) {
          final active =
              token != null &&
              _tokenPattern.hasMatch(token) &&
              expires != null &&
              expires > DateTime.now().millisecondsSinceEpoch;
          return _Exchange(token: active ? token : null, expires: active ? expires : null, refreshId: id);
        }
      } on FormatException {
        // A malformed entry cannot authorize a request.
      }
    }
    return _Exchange();
  }

  Future<void> _write(_Exchange state, {String? refreshId}) => state.token == null && refreshId == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: jsonEncode({'token': state.token, 'expires': state.expires, 'id': refreshId}));

  @override
  void close() => _inner.close();
}

final class _Exchange {
  _Exchange({this.token, this.expires, this.refreshId});

  String? token;
  int? expires;
  final String? refreshId;

  void clear() {
    token = null;
    expires = null;
  }
}
