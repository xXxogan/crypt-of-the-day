import 'dart:async';
import 'dart:convert';

import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/session_transport_native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _baseUrl = 'https://crypt.example';
const _firstToken = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _secondToken = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const _otherToken = 'ccccccccccccccccccccccccccccccccccccccccccc';

Uri _auth(String operation, [String baseUrl = _baseUrl]) => Uri.parse('$baseUrl/api/auth/$operation');

http.Response _session(String token, {String access = 'access', String suffix = ''}) => http.Response(
  jsonEncode({'access_token': access, 'expires_in': 900, 'account_id': '1'}),
  200,
  headers: {
    'set-cookie': 'crypt_refresh=$token; HttpOnly; Secure; SameSite=Strict; Path=/api/auth; Max-Age=900$suffix',
  },
);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('retains a timed-out refresh operation ID across transport recreation', () async {
    final first = createSessionTransport(_baseUrl);
    addTearDown(first.client.close);

    late String pendingId;
    await expectLater(
      first.refresh<void>((id) async {
        pendingId = id;
        throw TimeoutException('response lost');
      }),
      throwsA(isA<TimeoutException>()),
    );

    final restored = createSessionTransport(_baseUrl);
    addTearDown(restored.client.close);
    expect(await restored.refresh((id) async => id), pendingId);
    expect(await restored.refresh((id) async => id), isNot(pendingId));
  });

  test('restores a rotated cookie, reuses the failed refresh ID and drops the session on logout', () async {
    String? firstId;
    var refreshCount = 0;
    var wasLoggedOut = false;
    DailyApi open() {
      final transport = createSessionTransport(
        _baseUrl,
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/api/auth/login':
              expect(request.headers['cookie'], isNull);
              return _session(_firstToken);
            case '/api/auth/logout':
              expect(request.headers['cookie'], 'crypt_refresh=$_secondToken');
              wasLoggedOut = true;
              return http.Response('', 204);
            case '/api/auth/refresh':
              if (wasLoggedOut) {
                expect(request.headers['cookie'], isNull);
                return http.Response('{"error":"session_expired"}', 401);
              }
              expect(request.headers['cookie'], 'crypt_refresh=$_firstToken');
              final id = (jsonDecode(request.body) as Map<String, dynamic>)['refresh_id'] as String;
              if (++refreshCount == 1) {
                firstId = id;
                throw http.ClientException('response lost');
              }
              expect(id, firstId);
              return _session(_secondToken, access: 'access-renewed');
            default:
              fail('Unexpected auth request');
          }
        }),
      );
      final api = DailyApi(_baseUrl, MockClient((_) async => fail('Unexpected API request')), session: transport);
      addTearDown(api.close);
      return api;
    }

    await open().login('player', 'password');
    await expectLater(open().restoreSession(), throwsA(isA<DailyApiError>()));
    final restored = open();
    expect(await restored.restoreSession(), '1');
    await restored.logout();
    expect(restored.accountId, isNull);
    expect(await open().restoreSession(), isNull);
    expect(refreshCount, 2);
  });

  test('scopes the cookie to the configured origin and accepts no redirected replacement', () async {
    const otherUrl = 'https://other.example';
    var authorizedRequests = 0;
    final native = createSessionTransport(
      _baseUrl,
      client: MockClient((request) async {
        ++authorizedRequests;
        expect(request.followRedirects, isFalse);
        if (request.url == _auth('login')) return _session(_firstToken);
        expect(request.url, _auth('refresh'));
        expect(request.headers['cookie'], 'crypt_refresh=$_firstToken');
        return http.Response(
          '',
          307,
          headers: {'location': '$_baseUrl/elsewhere', 'set-cookie': _session(_secondToken).headers['set-cookie']!},
        );
      }),
    );
    final other = createSessionTransport(
      otherUrl,
      client: MockClient((request) async {
        expect(request.headers['cookie'], isNull);
        return http.Response('', 401);
      }),
    );
    addTearDown(native.client.close);
    addTearDown(other.client.close);

    await native.changeSession(() => native.client.post(_auth('login')));
    for (final redirected in [
      _auth('refresh', otherUrl),
      _auth('refresh', 'https://crypt.example:444'),
      _auth('refresh', 'http://crypt.example'),
      Uri.parse('$_baseUrl/api/runs'),
    ]) {
      await expectLater(native.refresh((_) => native.client.post(redirected)), throwsA(isA<http.ClientException>()));
    }
    expect((await other.refresh((_) => other.client.post(_auth('refresh', otherUrl)))).statusCode, 401);
    expect((await native.refresh((_) => native.client.post(_auth('refresh')))).statusCode, 307);
    expect((await native.refresh((_) => native.client.post(_auth('refresh')))).statusCode, 307);
    expect(authorizedRequests, 3);
  });

  test('drops the stored refresh cookie only after a successful password change', () async {
    var changed = false;
    DailyApi open() {
      final transport = createSessionTransport(
        _baseUrl,
        client: MockClient((request) async {
          switch (request.url.path) {
            case '/api/auth/login':
              return _session(_firstToken);
            case '/api/auth/password/confirm':
              expect(request.headers['authorization'], 'Bearer access');
              expect(request.headers['x-crypt-session'], '1');
              expect(request.headers['cookie'], 'crypt_refresh=$_firstToken');
              expect(request.followRedirects, isFalse);
              return changed ? http.Response('', 204) : http.Response('{"error":"invalid_code"}', 400);
            case '/api/auth/refresh':
              expect(request.headers['cookie'], isNull);
              return http.Response('{"error":"session_expired"}', 401);
            default:
              fail('Unexpected auth request');
          }
        }),
      );
      final api = DailyApi(_baseUrl, MockClient((_) async => fail('Unexpected API request')), session: transport);
      addTearDown(api.close);
      return api;
    }

    final api = open();
    await api.login('player@example.test', 'password');
    await expectLater(api.confirmPasswordChange('challenge', '000000', 'new-password'), throwsA(isA<DailyApiError>()));
    expect(api.accountId, '1');
    changed = true;
    await api.confirmPasswordChange('challenge', '004237', 'new-password');
    expect(api.accountId, isNull);
    expect(await open().restoreSession(), isNull);
  });

  test('retains the original refresh cookie when a rotated cookie has a Domain attribute', () async {
    final native = createSessionTransport(
      _baseUrl,
      client: MockClient((request) async {
        if (request.url == _auth('login')) return _session(_firstToken);
        expect(request.headers['cookie'], 'crypt_refresh=$_firstToken');
        return _session(_otherToken, suffix: '; Domain=crypt.example');
      }),
    );
    addTearDown(native.client.close);

    await native.changeSession(() => native.client.post(_auth('login')));
    for (var attempt = 0; attempt < 2; attempt++) {
      await expectLater(
        native.refresh((_) => native.client.post(_auth('refresh'))),
        throwsA(isA<http.ClientException>()),
      );
    }
  });

  test('discards a refresh response that arrives after the exchange times out', () async {
    final delayed = Completer<http.Response>();
    final sent = Completer<void>();
    var logins = 0;
    var refreshes = 0;
    final native = createSessionTransport(
      _baseUrl,
      client: MockClient((request) async {
        if (request.url == _auth('login')) return _session(++logins == 1 ? _firstToken : _secondToken);
        if (++refreshes == 1) {
          expect(request.headers['cookie'], 'crypt_refresh=$_firstToken');
          sent.complete();
          return delayed.future;
        }
        expect(request.headers['cookie'], 'crypt_refresh=$_secondToken');
        return _session(_otherToken);
      }),
    );
    addTearDown(native.client.close);

    await native.changeSession(() => native.client.post(_auth('login')));
    late Future<http.Response> pending;
    await expectLater(
      native.refresh((_) async {
        pending = native.client.post(_auth('refresh'));
        await sent.future;
        throw TimeoutException('response delayed');
      }),
      throwsA(isA<TimeoutException>()),
    );
    await native.changeSession(() => native.client.post(_auth('login')));
    delayed.complete(_session(_otherToken));
    await pending;
    expect((await native.refresh((_) => native.client.post(_auth('refresh')))).statusCode, 200);
  });
}
