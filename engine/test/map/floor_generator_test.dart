import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

void main() {
  const seeds = 1000;

  bool overlaps(Room a, Room b) =>
      a.x - 1 < b.x + b.w && b.x - 1 < a.x + a.w && a.y - 1 < b.y + b.h && b.y - 1 < a.y + a.h;

  test('$seeds seeds: connected, stairs farthest, rooms within limits', () {
    for (var seed = 0; seed < seeds; seed++) {
      final map = FloorGenerator.generate(seed);
      final reason = 'seed $seed';

      expect(map.rooms.length, inInclusiveRange(6, 10), reason: reason);
      for (final r in map.rooms) {
        expect(r.w, inInclusiveRange(4, 10), reason: reason);
        expect(r.h, inInclusiveRange(3, 7), reason: reason);
        expect(r.x >= 1 && r.y >= 1, isTrue, reason: reason);
        expect(r.x + r.w <= FloorMap.width - 1 && r.y + r.h <= FloorMap.height - 1, isTrue, reason: reason);
      }
      for (var i = 0; i < map.rooms.length; i++) {
        for (var j = i + 1; j < map.rooms.length; j++) {
          expect(overlaps(map.rooms[i], map.rooms[j]), isFalse, reason: '$reason rooms $i/$j');
        }
      }

      expect(map.entrance, map.rooms.first.center, reason: reason);
      expect(map.at(map.stairs), Tile.stairsDown, reason: reason);

      final d = Bfs.distances(map, map.entrance);
      var max = 0;
      for (var i = 0; i < d.length; i++) {
        final walkable = map.tiles[i] != Tile.wall.index;
        expect(d[i] >= 0, walkable, reason: '$reason cell $i');
        if (d[i] > max) max = d[i];
      }
      expect(d[map.stairs.y * FloorMap.width + map.stairs.x], max, reason: reason);
    }
  });

  test('border is always wall', () {
    for (var seed = 0; seed < 100; seed++) {
      final map = FloorGenerator.generate(seed);
      for (var x = 0; x < FloorMap.width; x++) {
        expect(map.at(Pos(x, 0)), Tile.wall);
        expect(map.at(Pos(x, FloorMap.height - 1)), Tile.wall);
      }
      for (var y = 0; y < FloorMap.height; y++) {
        expect(map.at(Pos(0, y)), Tile.wall);
        expect(map.at(Pos(FloorMap.width - 1, y)), Tile.wall);
      }
    }
  });

  test('same seed gives identical tiles, different seeds differ', () {
    final a = FloorGenerator.generate(0x1F2E3D4C);
    final b = FloorGenerator.generate(0x1F2E3D4C);
    expect(a.tiles, b.tiles);
    expect(a.entrance, b.entrance);
    expect(a.stairs, b.stairs);
    expect(FloorGenerator.generate(1).tiles, isNot(FloorGenerator.generate(2).tiles));
  });
}
