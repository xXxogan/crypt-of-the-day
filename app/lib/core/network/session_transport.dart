import 'package:http/http.dart' as http;

import 'request_id.dart';
import 'session_transport_native.dart' if (dart.library.js_interop) 'session_transport_web.dart' as platform;

abstract interface class SessionTransport {
  http.Client get client;

  /// Serializes cookie rotation and retains the id of an ambiguous refresh.
  Future<T> refresh<T>(Future<T> Function(String refreshId) exchange);

  Future<T> changeSession<T>(Future<T> Function() exchange);
}

SessionTransport sessionTransport(String baseUrl, {http.Client? client}) =>
    client == null ? platform.createSessionTransport(baseUrl) : MemorySessionTransport(client);

class MemorySessionTransport implements SessionTransport {
  MemorySessionTransport(this.client);

  @override
  final http.Client client;
  String? _refreshId;

  @override
  Future<T> refresh<T>(Future<T> Function(String refreshId) exchange) async {
    final result = await exchange(_refreshId ??= requestId());
    _refreshId = null;
    return result;
  }

  @override
  Future<T> changeSession<T>(Future<T> Function() exchange) async {
    final result = await exchange();
    _refreshId = null;
    return result;
  }
}
