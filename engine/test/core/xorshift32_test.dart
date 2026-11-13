import 'package:crypt_engine/src/core/xorshift32.dart';
import 'package:test/test.dart';

void main() {
  List<int> take(int seed, int n) {
    final r = Xorshift32(seed);
    return [for (var i = 0; i < n; i++) r.nextUint32()];
  }

  test('эталонные векторы', () {
    expect(take(1, 3), [0x00042021, 0x04080601, 0x9DCCA8C5]);
    expect(take(2463534242, 3), [0x2B1F4D63, 0x94DACB7A, 0x7B0859A0]);
    expect(take(0xFFFFFFFF, 3), [0x0003E01F, 0xFC07FDFF, 0x74BB9843]);
  });

  test('seed 0 заменяется на 0x9E3779B9', () {
    expect(Xorshift32(0).state, 0x9E3779B9);
    expect(take(0, 3), take(0x9E3779B9, 3));
  });

  test('значения в 0..0xFFFFFFFF, state ненулевой', () {
    final r = Xorshift32(12345);
    for (var i = 0; i < 10000; i++) {
      final v = r.nextUint32();
      expect(v, inInclusiveRange(1, 0xFFFFFFFF));
      expect(r.state, v);
    }
  });

  test('nextInt', () {
    final r = Xorshift32(7);
    expect(r.nextInt(1), 0);
    for (final bound in [2, 3, 10, 1000, 0x7FFFFFFF]) {
      for (var i = 0; i < 10000; i++) {
        expect(r.nextInt(bound), inInclusiveRange(0, bound - 1));
      }
    }
  });

  test('nextInt: недопустимый bound', () {
    final r = Xorshift32(7);
    expect(() => r.nextInt(0), throwsArgumentError);
    expect(() => r.nextInt(-1), throwsArgumentError);
    expect(() => r.nextInt(0x80000000), throwsArgumentError);
  });

  test('range включает обе границы', () {
    final r = Xorshift32(99);
    final seen = <int>{};
    for (var i = 0; i < 1000; i++) {
      seen.add(r.range(4, 7));
    }
    expect(seen, {4, 5, 6, 7});
    expect(r.range(5, 5), 5);
  });
}
