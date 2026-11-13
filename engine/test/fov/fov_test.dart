import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

const _w = FloorMap.width;

FloorMap _map(List<(int, int, int, int)> floorRects) {
  final tiles = Uint8List(_w * FloorMap.height);
  for (final (x0, y0, w, h) in floorRects) {
    for (var y = y0; y < y0 + h; y++) {
      for (var x = x0; x < x0 + w; x++) {
        tiles[y * _w + x] = Tile.floor.index;
      }
    }
  }
  return FloorMap(tiles: tiles, rooms: const [], entrance: const Pos(0, 0), stairs: const Pos(0, 0));
}

Uint8List _fov(FloorMap map, Pos origin) {
  final visible = Uint8List(_w * FloorMap.height);
  Fov.compute(map, origin, visible);
  return visible;
}

bool _sees(Uint8List v, int x, int y) => v[y * _w + x] == 1;

void main() {
  test('whole room and its walls are visible from the centre', () {
    final map = _map([(10, 10, 10, 6)]);
    final v = _fov(map, const Pos(15, 13));
    for (var y = 9; y <= 16; y++) {
      for (var x = 9; x <= 20; x++) {
        expect(_sees(v, x, y), isTrue, reason: '($x, $y)');
      }
    }
    expect(_sees(v, 21, 13), isFalse, reason: 'beyond the wall');
  });

  test('cells behind a wall are hidden', () {
    // Комната и отдельный зал за глухой стеной в одну клетку.
    final map = _map([(10, 10, 5, 5), (16, 10, 5, 5)]);
    final v = _fov(map, const Pos(12, 12));
    expect(_sees(v, 15, 12), isTrue, reason: 'the wall itself');
    expect(_sees(v, 16, 12), isFalse);
    expect(_sees(v, 18, 12), isFalse);
  });

  test('nothing beyond the radius', () {
    final map = _map([(1, 20, 40, 1)]);
    final v = _fov(map, const Pos(5, 20));
    expect(_sees(v, 5 + Fov.radius, 20), isTrue);
    expect(_sees(v, 5 + Fov.radius + 1, 20), isFalse);
  });

  test('previous result is cleared', () {
    final map = _map([(1, 20, 40, 1)]);
    final visible = Uint8List(_w * FloorMap.height);
    Fov.compute(map, const Pos(5, 20), visible);
    Fov.compute(map, const Pos(30, 20), visible);
    expect(_sees(visible, 5, 20), isFalse);
    expect(_sees(visible, 30, 20), isTrue);
  });

  test('symmetric between floor cells on generated floors', () {
    for (var seed = 0; seed < 30; seed++) {
      final map = FloorGenerator.generate(seed);
      final floors = [
        for (var i = 0; i < map.tiles.length; i++)
          if (map.tiles[i] != Tile.wall.index) Pos(i % _w, i ~/ _w),
      ];
      for (var k = 0; k < floors.length; k += 37) {
        final a = floors[k];
        final fromA = _fov(map, a);
        for (final b in floors) {
          if (a.chebyshev(b) > Fov.radius) continue;
          final fromB = _fov(map, b);
          expect(_sees(fromB, a.x, a.y), _sees(fromA, b.x, b.y), reason: 'seed $seed $a <-> $b');
        }
      }
    }
  });
}
