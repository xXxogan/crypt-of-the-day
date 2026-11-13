/// Веб-JS даёт 53-битные int, VM — 64-битные: арифметику приводим к 32 битам явно.
abstract final class U32 {
  static const mask = 0xFFFFFFFF;

  // Прямое a*b на вебе теряет младшие биты (результат выходит за 2^53), поэтому 16-битные половины.
  static int imul(int a, int b) {
    final ah = a >> 16;
    final al = a & 0xFFFF;
    final bh = b >> 16;
    final bl = b & 0xFFFF;
    return (al * bl + (((ah * bl + al * bh) & 0xFFFF) << 16)) & mask;
  }

  static int shl(int x, int k) => (x << k) & mask;

  static int not(int x) => ~x & mask;
}
