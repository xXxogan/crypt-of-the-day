import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

FloorMap _map(List<Pos> floor) {
  final tiles = Uint8List(FloorMap.width * FloorMap.height);
  for (final p in floor) {
    tiles[p.y * FloorMap.width + p.x] = Tile.floor.index;
  }
  return FloorMap(tiles: tiles, rooms: const [], entrance: floor.first, stairs: floor.last);
}

int _at(Int32List d, Pos p) => d[p.y * FloorMap.width + p.x];

void main() {
  test('distance counts 8-directional steps', () {
    final map = _map([
      for (var x = 1; x <= 5; x++)
        for (var y = 1; y <= 5; y++) Pos(x, y),
    ]);
    final d = Bfs.distances(map, const Pos(1, 1));
    expect(_at(d, const Pos(1, 1)), 0);
    expect(_at(d, const Pos(5, 5)), 4);
    expect(_at(d, const Pos(5, 1)), 4);
    expect(_at(d, const Pos(3, 2)), 2);
  });

  test('diagonal step between two walls is allowed, as for the player', () {
    final d = Bfs.distances(_map(const [Pos(1, 1), Pos(2, 2)]), const Pos(1, 1));
    expect(_at(d, const Pos(2, 2)), 1);
  });

  test('walls and unreachable floor are -1', () {
    final d = Bfs.distances(_map(const [Pos(1, 1), Pos(2, 1), Pos(10, 10)]), const Pos(1, 1));
    expect(_at(d, const Pos(2, 1)), 1);
    expect(_at(d, const Pos(10, 10)), -1);
    expect(_at(d, const Pos(0, 0)), -1);
  });
}
