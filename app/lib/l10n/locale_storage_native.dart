import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<File> _languageFile() async {
  final directory = await getApplicationSupportDirectory();
  return File('${directory.path}/language.txt');
}

Future<String?> readLanguage() async {
  final file = await _languageFile();
  return await file.exists() ? file.readAsString() : null;
}

Future<void> writeLanguage(String language) async {
  final file = await _languageFile();
  await file.parent.create(recursive: true);
  final pending = File('${file.path}.next');
  await pending.writeAsString(language, flush: true);
  await pending.rename(file.path);
}
