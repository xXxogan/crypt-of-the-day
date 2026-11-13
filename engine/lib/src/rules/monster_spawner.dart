import '../core/xorshift32.dart';
import '../entities/monster.dart';
import '../entities/monster_kind.dart';
import '../geo/pos.dart';
import '../map/floor_map.dart';
import '../map/tile.dart';

abstract final class MonsterSpawner {
  static const minCount = 4;
  static const maxCount = 8;
  static const _attemptsPerMonster = 50;

  /// Монстры только в комнатах, кроме комнаты входа: первый ход игрока не начинается с драки.
  static List<Monster> spawn(FloorMap map, Xorshift32 rng) {
    final count = rng.range(minCount, maxCount);
    final totalWeight = MonsterKind.values.fold(0, (sum, k) => sum + k.spawnWeight);
    final monsters = <Monster>[];
    if (map.rooms.length < 2) return monsters;
    for (var id = 0; id < count; id++) {
      final kind = _pickKind(rng.nextInt(totalWeight));
      for (var attempt = 0; attempt < _attemptsPerMonster; attempt++) {
        final room = map.rooms[1 + rng.nextInt(map.rooms.length - 1)];
        final pos = Pos(room.x + rng.nextInt(room.w), room.y + rng.nextInt(room.h));
        if (map.at(pos) != Tile.floor || monsters.any((m) => m.pos == pos)) continue;
        monsters.add(Monster(id: monsters.length, kind: kind, pos: pos, hp: kind.maxHp));
        break;
      }
    }
    return monsters;
  }

  static MonsterKind _pickKind(int roll) {
    var r = roll;
    for (final kind in MonsterKind.values) {
      if (r < kind.spawnWeight) return kind;
      r -= kind.spawnWeight;
    }
    return MonsterKind.values.last;
  }
}
