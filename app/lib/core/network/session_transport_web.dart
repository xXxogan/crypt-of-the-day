import 'dart:js_interop';

import 'package:http/browser_client.dart';
import 'package:web/web.dart';

import 'request_id.dart';
import 'session_transport.dart';

SessionTransport createSessionTransport(String baseUrl) => _WebSessionTransport(baseUrl);

class _WebSessionTransport implements SessionTransport {
  _WebSessionTransport(String baseUrl) : _key = 'crypt.refresh:$baseUrl';

  final String _key;

  @override
  final client = BrowserClient()..withCredentials = true;

  @override
  Future<T> refresh<T>(Future<T> Function(String refreshId) exchange) => _exclusive(() async {
    final storage = window.localStorage;
    final id = storage.getItem(_key) ?? requestId();
    storage.setItem(_key, id);
    final result = await exchange(id);
    storage.removeItem(_key);
    return result;
  });

  @override
  Future<T> changeSession<T>(Future<T> Function() exchange) => _exclusive(() async {
    final result = await exchange();
    window.localStorage.removeItem(_key);
    return result;
  });

  Future<T> _exclusive<T>(Future<T> Function() operation) async {
    late T result;
    Object? error;
    StackTrace? trace;
    Future<JSAny?> run() async {
      try {
        result = await operation();
      } catch (failure, stack) {
        error = failure;
        trace = stack;
      }
      return null;
    }

    await window.navigator.locks.request(_key, ((Lock _) => run().toJS).toJS).toDart;
    if (error case final failure?) Error.throwWithStackTrace(failure, trace!);
    return result;
  }
}
