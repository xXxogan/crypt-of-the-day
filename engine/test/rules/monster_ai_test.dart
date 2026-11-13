import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/rules/monster_ai.dart';
import 'package:test/test.dart';

const _w = FloorMap.width;

FloorMap _room() {
  final tiles = Uint8List(_w * FloorMap.height);
  for (var y = 5; y < 15; y++) {
    for (var x = 5; x < 25; x++) {
      tiles[y * _w + x] = Tile.floor.index;
    }
  }
  return FloorMap(tiles: tiles, rooms: const [], entrance: const Pos(5, 5), stairs: const Pos(6, 6));
}

Uint8List _visible(FloorMap map, Pos player) {
  final v = Uint8List(_w * FloorMap.height);
  Fov.compute(map, player, v);
  return v;
}

Monster _m(int id, Pos p) => Monster(id: id, kind: MonsterKind.goblin, pos: p, hp: 6);

void main() {
  final map = _room();

  MonsterMove decide(Monster m, Pos player, {List<Monster>? all, Uint8List? visible}) =>
      MonsterAi.decide(m, map: map, player: player, visible: visible ?? _visible(map, player), monsters: all ?? [m]);

  test('a monster that sees the player steps closer', () {
    final m = _m(0, const Pos(10, 10));
    final move = decide(m, const Pos(14, 10));
    expect(move, isA<MonsterSteps>().having((s) => s.to, 'to', const Pos(11, 10)));
  });

  test('straight line is preferred over a diagonal of equal Chebyshev distance', () {
    final move = decide(_m(0, const Pos(10, 10)), const Pos(10, 6));
    expect((move as MonsterSteps).to, const Pos(10, 9));
  });

  test('a monster that does not see the player stays', () {
    final m = _m(0, const Pos(10, 10));
    final move = decide(m, const Pos(14, 10), visible: Uint8List(_w * FloorMap.height));
    expect(move, isA<MonsterStays>());
  });

  test('adjacent monster attacks', () {
    expect(decide(_m(0, const Pos(10, 10)), const Pos(11, 11)), isA<MonsterAttacks>());
  });

  test('never steps onto another monster; stays if no cell is strictly closer', () {
    // Игрок (5,10) в углу у стены, перед ним монстр 0, за ним монстр 1.
    final front = _m(0, const Pos(7, 10));
    final back = _m(1, const Pos(8, 10));
    final all = [front, back];
    final move = decide(back, const Pos(5, 10), all: all);
    if (move is MonsterSteps) {
      expect(move.to, isNot(front.pos));
      expect(move.to.chebyshev(const Pos(5, 10)), lessThan(back.pos.chebyshev(const Pos(5, 10))));
    }
  });

  test('blocked in a dead end with no closer free cell -> stays', () {
    final tiles = Uint8List(_w * FloorMap.height);
    for (var x = 5; x <= 9; x++) {
      tiles[10 * _w + x] = Tile.floor.index;
    }
    final corridor = FloorMap(tiles: tiles, rooms: const [], entrance: const Pos(5, 10), stairs: const Pos(9, 10));
    final front = _m(0, const Pos(7, 10));
    final back = _m(1, const Pos(8, 10));
    final move = MonsterAi.decide(
      back,
      map: corridor,
      player: const Pos(5, 10),
      visible: _visible(corridor, const Pos(5, 10)),
      monsters: [front, back],
    );
    expect(move, isA<MonsterStays>());
  });
}
