import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'attempt_storage.dart';

AttemptStorage createAttemptStorage() => FileAttemptStorage(() async {
  final support = await getApplicationSupportDirectory();
  return Directory('${support.path}/daily-attempts');
});

final class FileAttemptStorage implements AttemptStorage {
  FileAttemptStorage(this._directory);

  final Future<Directory> Function() _directory;

  // File locks are process-wide on POSIX. This queue also serializes writes
  // from separate storage instances on the app's UI isolate.
  static final _writes = <String, Future<void>>{};

  @override
  Future<List<String>> keys() async => (await _entries()).keys.toList();

  @override
  Future<String?> read(String key) async => (await _entries())[key];

  Future<Map<String, String>> _entries() async {
    try {
      final directory = await _directory();
      return await _read(File('${directory.path}/attempts.json'));
    } on Exception {
      throw const AttemptStorageError();
    }
  }

  @override
  Future<bool> replace(String key, {required String? expected, required String? value}) async {
    try {
      final directory = await _directory();
      final path = directory.absolute.path;
      final preceding = _writes[path] ?? Future<void>.value();
      final write = preceding.then((_) => _replace(directory, key, expected, value));
      final settled = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
      _writes[path] = settled;
      try {
        return await write;
      } finally {
        if (identical(_writes[path], settled)) _writes.remove(path);
      }
    } on Exception {
      throw const AttemptStorageError();
    }
  }

  Future<bool> _replace(Directory directory, String key, String? expected, String? value) async {
    await directory.create(recursive: true);
    final lock = await File('${directory.path}/attempts.lock').open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.blockingExclusive);
      final file = File('${directory.path}/attempts.json');
      final entries = await _read(file);
      if (entries[key] != expected) return false;
      if (value == null) {
        entries.remove(key);
      } else {
        entries[key] = value;
      }
      final next = File('${directory.path}/attempts.next');
      await next.writeAsString(jsonEncode(entries), flush: true);
      await next.rename(file.path);
      return true;
    } finally {
      await lock.close();
    }
  }

  static Future<Map<String, String>> _read(File file) async {
    if (!await file.exists()) return {};
    final data = jsonDecode(await file.readAsString());
    if (data is! Map<String, dynamic> || data.values.any((value) => value is! String)) {
      throw const AttemptStorageError();
    }
    return Map<String, String>.from(data);
  }
}
