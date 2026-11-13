import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/core/xorshift32.dart';
import 'package:crypt_engine/src/rules/monster_spawner.dart';
import 'package:test/test.dart';

List<Monster> _spawn(int seed) {
  final map = FloorGenerator.generate(seed);
  return MonsterSpawner.spawn(map, Xorshift32(Seeds.stream(seed, RngStream.monsters)));
}

void main() {
  test('200 seeds: 4..8 monsters on free floor outside the entrance room', () {
    for (var seed = 0; seed < 200; seed++) {
      final map = FloorGenerator.generate(seed);
      final monsters = MonsterSpawner.spawn(map, Xorshift32(Seeds.stream(seed, RngStream.monsters)));
      final entranceRoom = map.rooms.first;
      expect(monsters.length, inInclusiveRange(4, 8), reason: 'seed $seed');
      expect([for (final m in monsters) m.id], List.generate(monsters.length, (i) => i), reason: 'seed $seed');
      expect(monsters.map((m) => m.pos).toSet().length, monsters.length, reason: 'seed $seed: same cell');
      for (final m in monsters) {
        expect(map.at(m.pos), Tile.floor, reason: 'seed $seed ${m.pos}');
        final inEntrance =
            m.pos.x >= entranceRoom.x &&
            m.pos.x < entranceRoom.x + entranceRoom.w &&
            m.pos.y >= entranceRoom.y &&
            m.pos.y < entranceRoom.y + entranceRoom.h;
        expect(inEntrance, isFalse, reason: 'seed $seed ${m.pos}');
        expect(m.hp, m.kind.maxHp);
      }
    }
  });

  test('deterministic for the same seed', () {
    String describe(List<Monster> ms) => ms.map((m) => '${m.id}:${m.kind.name}:${m.pos}').join(',');
    expect(describe(_spawn(42)), describe(_spawn(42)));
    expect(describe(_spawn(42)), isNot(describe(_spawn(43))));
  });

  test('all three kinds show up across seeds', () {
    final kinds = {for (var seed = 0; seed < 50; seed++) ..._spawn(seed).map((m) => m.kind)};
    expect(kinds, MonsterKind.values.toSet());
  });
}
