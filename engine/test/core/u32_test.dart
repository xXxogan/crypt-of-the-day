import 'package:crypt_engine/src/core/u32.dart';
import 'package:test/test.dart';

void main() {
  test('imul на краях', () {
    expect(U32.imul(0xFFFFFFFF, 0xFFFFFFFF), 1);
    expect(U32.imul(0xFFFFFFFF, 2), 0xFFFFFFFE);
    expect(U32.imul(0x811C9DC5, 16777619), _ref(0x811C9DC5, 16777619));
    expect(U32.imul(0, 0xFFFFFFFF), 0);
  });

  test('shl обрезает по маске', () {
    expect(U32.shl(0xFFFFFFFF, 13), 0xFFFFE000);
    expect(U32.shl(1, 31), 0x80000000);
    expect(U32.shl(0x80000000, 1), 0);
  });

  test('not', () {
    expect(U32.not(0), 0xFFFFFFFF);
    expect(U32.not(0xFFFFFFFF), 0);
    expect(U32.not(0x0F0F0F0F), 0xF0F0F0F0);
  });
}

// Эталон через BigInt: не зависит от целочисленной семантики платформы.
int _ref(int a, int b) => (BigInt.from(a) * BigInt.from(b) & BigInt.from(0xFFFFFFFF)).toInt();
