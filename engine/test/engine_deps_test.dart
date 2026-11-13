@TestOn('vm')
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('crypt_engine does not depend on flutter or flame (AC-1)', () {
    final result = Process.runSync('dart', ['pub', 'deps', '--style=compact'], runInShell: true);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    // В pub workspace выводятся все пакеты; берём только секцию crypt_engine до следующего пакета.
    final lines = (result.stdout as String).split('\n');
    final start = lines.indexWhere((l) => l.startsWith('crypt_engine '));
    expect(start, isNot(-1));
    final end = lines.indexWhere(
      (l) => l.isNotEmpty && !l.startsWith(' ') && !l.startsWith('-') && !l.contains('dependencies:'),
      start + 1,
    );
    final section = lines.sublist(start, end == -1 ? lines.length : end).join('\n');
    expect(section, contains('test '), reason: 'parsed the wrong section:\n$section');
    expect(RegExp(r'\b(flutter|flame)\b').hasMatch(section), isFalse, reason: section);
  });
}
