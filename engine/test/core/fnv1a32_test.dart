import 'package:crypt_engine/src/core/fnv1a32.dart';
import 'package:test/test.dart';

void main() {
  test('эталонные векторы', () {
    expect(Fnv1a32.ofBytes([]), 0x811C9DC5);
    expect(Fnv1a32.ofBytes('a'.codeUnits), 0xE40C292C);
    expect(Fnv1a32.ofBytes('foobar'.codeUnits), 0xBF9CF968);
  });

  test('addU32 — 4 байта little-endian', () {
    final a = Fnv1a32()..addU32(0x04030201);
    expect(a.value, Fnv1a32.ofBytes([1, 2, 3, 4]));
  });
}
