import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart';

import 'attempt_storage.dart';

AttemptStorage createAttemptStorage() => _IndexedAttemptStorage();

class _IndexedAttemptStorage implements AttemptStorage {
  static const _store = 'attempts';

  Future<IDBDatabase>? _opening;

  Future<IDBDatabase> _open() async {
    if (_opening case final pending?) return pending;
    final completer = Completer<IDBDatabase>();
    final future = completer.future;
    _opening = future;
    try {
      final request = window.indexedDB.open('crypt-of-the-day', 1);
      request.onupgradeneeded = ((Event _) {
        (request.result! as IDBDatabase).createObjectStore(_store);
      }).toJS;
      request.onsuccess = ((Event _) => completer.complete(request.result! as IDBDatabase)).toJS;
      request.onerror = ((Event _) => completer.completeError(const AttemptStorageError())).toJS;
      return await future;
    } on Object {
      _opening = null;
      throw const AttemptStorageError();
    }
  }

  @override
  Future<List<String>> keys() async {
    try {
      final database = await _open();
      final completion = Completer<List<String>>();
      final request = database.transaction(_store.toJS).objectStore(_store).getAllKeys();
      request.onsuccess = ((Event _) {
        final keys = (request.result! as JSArray<JSString>).toDart;
        completion.complete([for (final key in keys) key.toDart]);
      }).toJS;
      request.onerror = ((Event _) => completion.completeError(const AttemptStorageError())).toJS;
      return await completion.future;
    } on Object {
      throw const AttemptStorageError();
    }
  }

  @override
  Future<String?> read(String key) async {
    try {
      final database = await _open();
      final completion = Completer<String?>();
      final request = database.transaction(_store.toJS).objectStore(_store).get(key.toJS);
      request.onsuccess = ((Event _) => completion.complete(_readString(request))).toJS;
      request.onerror = ((Event _) => completion.completeError(const AttemptStorageError())).toJS;
      return await completion.future;
    } on Object {
      throw const AttemptStorageError();
    }
  }

  @override
  Future<bool> replace(String key, {required String? expected, required String? value}) async {
    try {
      final database = await _open();
      final transaction = database.transaction(_store.toJS, 'readwrite', IDBTransactionOptions(durability: 'strict'));
      final store = transaction.objectStore(_store);
      final request = store.get(key.toJS);
      final completion = Completer<bool>();
      var updated = false;
      transaction.oncomplete = ((Event _) => completion.complete(updated)).toJS;
      transaction.onabort = ((Event _) => completion.completeError(const AttemptStorageError())).toJS;
      request.onsuccess = ((Event _) {
        if (_readString(request) != expected) return;
        if (value == null) {
          store.delete(key.toJS);
        } else {
          store.put(value.toJS, key.toJS);
        }
        updated = true;
      }).toJS;
      return await completion.future;
    } on Object {
      throw const AttemptStorageError();
    }
  }

  static String? _readString(IDBRequest request) => (request.result as JSString?)?.toDart;
}
