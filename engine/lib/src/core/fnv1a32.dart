import 'u32.dart';

final class Fnv1a32 {
  Fnv1a32();

  static const _prime = 16777619;

  int _h = 0x811C9DC5;

  void addByte(int b) {
    _h = U32.imul(_h ^ (b & 0xFF), _prime);
  }

  void addU32(int v) {
    for (var i = 0; i < 4; i++) {
      addByte((v >> (8 * i)) & 0xFF);
    }
  }

  int get value => _h;

  static int ofBytes(List<int> bytes) {
    final f = Fnv1a32();
    bytes.forEach(f.addByte);
    return f.value;
  }
}
