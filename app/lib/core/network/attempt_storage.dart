abstract interface class AttemptStorage {
  Future<List<String>> keys();
  Future<String?> read(String key);
  Future<bool> replace(String key, {required String? expected, required String? value});
}

final class MemoryAttemptStorage implements AttemptStorage {
  final _values = <String, String>{};

  @override
  Future<List<String>> keys() async => _values.keys.toList();

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<bool> replace(String key, {required String? expected, required String? value}) async {
    if (_values[key] != expected) return false;
    if (value == null) {
      _values.remove(key);
    } else {
      _values[key] = value;
    }
    return true;
  }
}

class AttemptStorageError implements Exception {
  const AttemptStorageError();
}

final class MissingAttemptError extends AttemptStorageError {
  const MissingAttemptError();
}
