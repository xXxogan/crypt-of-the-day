import 'dart:typed_data';

import '../geo/direction.dart';
import '../geo/pos.dart';
import 'floor_map.dart';

abstract final class Bfs {
  /// Шаги по 8 направлениям без запрета «срезать угол» — как ходит игрок.
  /// Индекс `y * FloorMap.width + x`, -1 — стена или недостижимо.
  static Int32List distances(FloorMap map, Pos from) {
    const w = FloorMap.width;
    final dist = Int32List(w * FloorMap.height)..fillRange(0, w * FloorMap.height, -1);
    if (!map.isWalkable(from)) return dist;
    final queue = Int32List(w * FloorMap.height);
    var head = 0;
    var tail = 0;
    final start = from.y * w + from.x;
    dist[start] = 0;
    queue[tail++] = start;
    while (head < tail) {
      final i = queue[head++];
      final p = Pos(i % w, i ~/ w);
      for (final d in Direction.values) {
        final n = p + d;
        if (!map.isWalkable(n)) continue;
        final j = n.y * w + n.x;
        if (dist[j] != -1) continue;
        dist[j] = dist[i] + 1;
        queue[tail++] = j;
      }
    }
    return dist;
  }
}
