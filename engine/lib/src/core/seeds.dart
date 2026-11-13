import 'fnv1a32.dart';

/// Порядок значений входит в формат забега: индекс участвует в хэше.
enum RngStream { map, monsters, combat }

abstract final class Seeds {
  static int floor(int daySeed, int floorNumber) {
    final h = Fnv1a32()
      ..addU32(daySeed)
      ..addU32(floorNumber);
    return h.value;
  }

  static int stream(int floorSeed, RngStream stream) {
    final h = Fnv1a32()
      ..addU32(floorSeed)
      ..addU32(stream.index + 1);
    return h.value;
  }
}
