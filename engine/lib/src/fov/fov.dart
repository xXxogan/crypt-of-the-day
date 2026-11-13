import 'dart:typed_data';

import '../geo/pos.dart';
import '../map/floor_map.dart';
import '../map/tile.dart';

/// Symmetric shadowcasting (Albert Ford, 2020): пол A видит пол B ⇔ B видит A.
/// Наклоны — целые дроби num/den (den > 0): double в движке запрещён (S-01).
abstract final class Fov {
  static const radius = 8;

  static void compute(FloorMap map, Pos origin, Uint8List visible) {
    visible.fillRange(0, visible.length, 0);
    _reveal(map, visible, origin, 0, 0);
    for (final q in _Quadrant.values) {
      _scan(map, origin, visible, q, 1, -1, 1, 1, 1);
    }
  }

  static void _scan(
    FloorMap map,
    Pos o,
    Uint8List visible,
    _Quadrant q,
    int depth,
    int sNum,
    int sDen,
    int eNum,
    int eDen,
  ) {
    if (depth > radius) return;
    var startNum = sNum;
    var startDen = sDen;
    final minCol = _floorDiv(2 * depth * startNum + startDen, 2 * startDen);
    final maxCol = _ceilDiv(2 * depth * eNum - eDen, 2 * eDen);
    bool? prevWall;
    for (var col = minCol; col <= maxCol; col++) {
      final p = q.transform(o, depth, col);
      final wall = map.at(p) == Tile.wall;
      final symmetric = col * startDen >= depth * startNum && col * eDen <= depth * eNum;
      if (wall || symmetric) _reveal(map, visible, p, depth, col);
      if (prevWall == true && !wall) {
        startNum = 2 * col - 1;
        startDen = 2 * depth;
      }
      if (prevWall == false && wall) {
        _scan(map, o, visible, q, depth + 1, startNum, startDen, 2 * col - 1, 2 * depth);
      }
      prevWall = wall;
    }
    if (prevWall == false) _scan(map, o, visible, q, depth + 1, startNum, startDen, eNum, eDen);
  }

  static void _reveal(FloorMap map, Uint8List visible, Pos p, int depth, int col) {
    if (!map.inBounds(p) || depth * depth + col * col > radius * radius) return;
    visible[p.y * FloorMap.width + p.x] = 1;
  }

  // Dart `~/` округляет к нулю, а для отрицательных колонок нужен floor/ceil.
  static int _floorDiv(int a, int b) => a >= 0 ? a ~/ b : -((-a + b - 1) ~/ b);

  static int _ceilDiv(int a, int b) => -_floorDiv(-a, b);
}

enum _Quadrant {
  north,
  east,
  south,
  west;

  Pos transform(Pos o, int row, int col) => switch (this) {
    north => Pos(o.x + col, o.y - row),
    south => Pos(o.x + col, o.y + row),
    east => Pos(o.x + row, o.y + col),
    west => Pos(o.x - row, o.y + col),
  };
}
