import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/rules/state_codec.dart';
import 'package:crypt_engine/src/rules/monster_spawner.dart';
import 'package:crypt_engine/src/core/xorshift32.dart';
import 'package:test/test.dart';

const _w = FloorMap.width;

/// Идёт к первому монстру, пока он не станет соседним; null, если забег закончился раньше.
GameSession? _approach(int seed) {
  final s = GameSession.start(seed);
  if (s.state.monsters.isEmpty) return null;
  final id = s.state.monsters.first.id;
  final path = Bfs.distances(s.state.map, s.state.monsters.first.pos);
  for (var t = 0; t < 300; t++) {
    final st = s.state;
    if (st.status != RunStatus.playing) return null;
    final m = st.monsters.where((x) => x.id == id).firstOrNull;
    if (m == null) return null;
    if (m.pos.chebyshev(st.playerPos) == 1) return s;
    final here = path[st.playerPos.y * _w + st.playerPos.x];
    final step = Direction.values.firstWhere((d) {
      final n = st.playerPos + d;
      return st.map.isWalkable(n) && path[n.y * _w + n.x] == here - 1;
    });
    s.apply(Move(step));
  }
  return null;
}

/// Стоит рядом с монстром и ждёт, пока тот не убьёт игрока.
GameSession? _deadSession(int seed) {
  final s = _approach(seed);
  if (s == null) return null;
  for (var t = 0; t < 400 && s.state.status == RunStatus.playing; t++) {
    s.apply(const Wait());
  }
  return s.state.status == RunStatus.dead ? s : null;
}

GameAction _scripted(int i) => GameAction.decode((i * 7 + i ~/ 3) % 9);

GameSession _played(int seed, int turns) {
  final s = GameSession.start(seed);
  for (var i = 0; i < turns; i++) {
    s.apply(_scripted(i));
  }
  return s;
}

void main() {
  group('serialize / deserialize', () {
    test('round-trip is byte-identical across seeds and after dozens of turns', () {
      for (var seed = 0; seed < 8; seed++) {
        for (final turns in [0, 1, 40, 90]) {
          final s = _played(seed, turns);
          final bytes = s.serialize();
          final back = GameSession.deserialize(bytes);
          expect(back.serialize(), orderedEquals(bytes), reason: 'seed $seed turns $turns');
          expect(back.stateHash(), s.stateHash());
        }
      }
    });

    test('round-trip of a dead player, with negative hp', () {
      GameSession? dead;
      for (var seed = 0; seed < 60 && dead == null; seed++) {
        dead = _deadSession(seed);
      }
      expect(dead, isNotNull, reason: 'no seed produced a death');
      expect(dead!.state.playerHp, lessThanOrEqualTo(0));
      final bytes = dead.serialize();
      final back = GameSession.deserialize(bytes);
      expect(back.state.status, RunStatus.dead);
      expect(back.state.causeOfDeath, dead.state.causeOfDeath);
      expect(back.state.playerHp, dead.state.playerHp);
      expect(back.serialize(), orderedEquals(bytes));
    });

    test('negative hp is written as u32 two-complement and read back signed', () {
      final snap = SessionSnapshot(
        daySeed: 7,
        floorNumber: 1,
        turn: 3,
        status: RunStatus.dead,
        causeOfDeath: MonsterKind.orc,
        playerPos: const Pos(4, 5),
        playerHp: -3,
        floorsCompleted: 0,
        rngMonstersState: 11,
        rngCombatState: 12,
        killed: [MonsterKind.rat],
        monsters: [Monster(id: 2, kind: MonsterKind.goblin, pos: const Pos(1, 2), hp: -1)],
        tiles: Uint8List(_w * FloorMap.height),
        explored: Uint8List(_w * FloorMap.height),
      );
      final bytes = StateCodec.encode(snap);
      final d = ByteData.sublistView(bytes);
      expect(d.getUint32(8 * 4, Endian.little), 0xFFFFFFFD);
      final back = StateCodec.decode(bytes);
      expect(back.playerHp, -3);
      expect(back.monsters.single.hp, -1);
      expect(back.causeOfDeath, MonsterKind.orc);
      expect(back.killed, [MonsterKind.rat]);
    });

    test('layout: header words in contract order', () {
      final s = GameSession.start(0x01020304);
      final d = ByteData.sublistView(s.serialize());
      expect(d.getUint32(0, Endian.little), RunRecord.formatVersion);
      expect(d.getUint32(4, Endian.little), 0x01020304);
      expect(d.getUint32(8, Endian.little), 1);
      expect(d.getUint32(12, Endian.little), 0);
      expect(d.getUint32(16, Endian.little), RunStatus.playing.index);
      expect(d.getUint32(20, Endian.little), 0);
      expect(d.getUint32(24, Endian.little), s.state.playerPos.x);
      expect(d.getUint32(28, Endian.little), s.state.playerPos.y);
      expect(d.getUint32(32, Endian.little), Player.maxHp);
      expect(d.getUint32(36, Endian.little), 0, reason: 'floorsCompleted');

      // Порядок rng в формате входит в эталонный хэш: сверяем с независимо посчитанными состояниями.
      final floorSeed = Seeds.floor(0x01020304, 1);
      final rngMonsters = Xorshift32(Seeds.stream(floorSeed, RngStream.monsters));
      MonsterSpawner.spawn(s.state.map, rngMonsters);
      expect(d.getUint32(40, Endian.little), rngMonsters.state, reason: 'rngMonsters after spawn');
      expect(d.getUint32(44, Endian.little), Seeds.stream(floorSeed, RngStream.combat), reason: 'rngCombat untouched');

      final vial = s.state.vial!;
      expect(d.getUint32(48, Endian.little), vial.y * _w + vial.x + 1);
      expect(d.getUint32(52, Endian.little), 0, reason: 'killed.length');
      final monsters = s.state.monsters;
      expect(d.getUint32(56, Endian.little), monsters.length);
      final m = monsters.first;
      expect(
        [for (var i = 0; i < 5; i++) d.getUint32(60 + 4 * i, Endian.little)],
        [m.id, m.kind.index, m.pos.x, m.pos.y, m.hp],
      );
      final tilesAt = 60 + 20 * monsters.length;
      expect(d.buffer.asUint8List(d.offsetInBytes + tilesAt, s.state.map.tiles.length), s.state.map.tiles);
    });

    test('deserialized session continues exactly like the original', () {
      for (var seed = 0; seed < 6; seed++) {
        final a = _played(seed, 30);
        final b = GameSession.deserialize(a.serialize());
        for (var i = 30; i < 150; i++) {
          final act = _scripted(i);
          expect(b.apply(act).runtimeType, a.apply(act).runtimeType);
          expect(b.stateHash(), a.stateHash(), reason: 'seed $seed step $i');
        }
      }
    });

    test('deserialized session has an empty log and recomputed visibility', () {
      final a = _played(3, 25);
      final b = GameSession.deserialize(a.serialize());
      expect(b.log, isEmpty);
      expect(b.state.visible, orderedEquals(a.state.visible));
      expect(b.state.explored, orderedEquals(a.state.explored));
    });
  });

  group('deserialize rejects broken input', () {
    late Uint8List good;
    setUpAll(() => good = _played(2, 20).serialize());

    void expectBad(Uint8List bytes, String reason) {
      expect(() => GameSession.deserialize(bytes), throwsFormatException, reason: reason);
    }

    Uint8List patched(void Function(ByteData d) f) {
      final copy = Uint8List.fromList(good);
      f(ByteData.sublistView(copy));
      return copy;
    }

    test('empty and truncated buffers', () {
      expectBad(Uint8List(0), 'empty');
      expectBad(Uint8List.sublistView(good, 0, 10), 'short header');
      expectBad(Uint8List.sublistView(good, 0, good.length - 1), 'short explored');
    });

    test('extra trailing byte', () {
      expectBad(Uint8List.fromList([...good, 0]), 'trailing');
    });

    test('wrong version', () {
      expectBad(patched((d) => d.setUint32(0, 4, Endian.little)), 'version');
    });

    test('unknown enum indices', () {
      expectBad(patched((d) => d.setUint32(16, 3, Endian.little)), 'status');
      expectBad(patched((d) => d.setUint32(20, 4, Endian.little)), 'cause');
    });

    test('zero rng state', () {
      expectBad(patched((d) => d.setUint32(40, 0, Endian.little)), 'rngMonsters');
      expectBad(patched((d) => d.setUint32(44, 0, Endian.little)), 'rngCombat');
    });

    test('unsupported floor number', () {
      expectBad(patched((d) => d.setUint32(8, 2, Endian.little)), 'floor');
    });

    test('tampered tile', () {
      final copy = Uint8List.fromList(good);
      final tilesAt = copy.length - 2 * _w * FloorMap.height;
      copy[tilesAt] = copy[tilesAt] == 0 ? 1 : 0;
      expectBad(copy, 'tile');
    });

    test('tile value outside Tile range in explored section is rejected', () {
      final copy = Uint8List.fromList(good);
      copy[copy.length - 1] = 2;
      expectBad(copy, 'explored');
    });
  });
}
