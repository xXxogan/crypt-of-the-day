import 'u32.dart';

final class Xorshift32 {
  Xorshift32(int seed) : _state = seed == 0 ? 0x9E3779B9 : seed & U32.mask;

  int _state;

  int get state => _state;

  int nextUint32() {
    var x = _state;
    x ^= U32.shl(x, 13);
    x ^= x >> 17;
    x ^= U32.shl(x, 5);
    return _state = x;
  }

  int nextInt(int bound) {
    if (bound < 1 || bound > 0x7FFFFFFF) {
      throw ArgumentError.value(bound, 'bound', 'must be in 1..0x7FFFFFFF');
    }
    // Отбрасываем хвост, не кратный bound, иначе младшие значения выпадают чаще.
    final limit = U32.mask + 1 - ((U32.mask + 1) % bound);
    var v = nextUint32();
    while (v >= limit) {
      v = nextUint32();
    }
    return v % bound;
  }

  int range(int min, int maxInclusive) => min + nextInt(maxInclusive - min + 1);
}
