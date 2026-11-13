import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/rules/monster_ai.dart';
import 'package:test/test.dart';

void main() {
  late GameSession session;

  setUp(() => session = GameSession.start(1));

  test('starts on the entrance, playing, turn 0, full hp', () {
    final s = session.state;
    expect(s.playerPos, s.map.entrance);
    expect(s.status, RunStatus.playing);
    expect(s.turn, 0);
    expect(s.playerHp, Player.maxHp);
    expect(s.map.isWalkable(s.playerPos), isTrue);
  });

  test('floor 1 is generated from the floor seed, not the raw day seed', () {
    expect(session.state.map.tiles, FloorGenerator.generate(Seeds.floor(1, 1)).tiles);
  });

  test('move in each of 8 directions shifts by its vector on open floor', () {
    for (final d in Direction.values) {
      final s = GameSession.start(1);
      final from = s.state.playerPos;
      final result = s.apply(Move(d));
      expect(result, isA<Accepted>());
      expect(s.state.playerPos, Pos(from.x + d.dx, from.y + d.dy), reason: '$d');
      expect(s.state.turn, 1);
    }
  });

  test('bumping a wall keeps position and spends a turn', () {
    while (session.state.map.isWalkable(session.state.playerPos + Direction.w)) {
      session.apply(const Move(Direction.w));
    }
    final before = session.state.playerPos;
    final turn = session.state.turn;
    final result = session.apply(const Move(Direction.w));
    expect((result as Accepted).events, [const PlayerBumpedWall()]);
    expect(session.state.playerPos, before);
    expect(session.state.turn, turn + 1);
  });

  test('wait spends a turn without moving', () {
    final before = session.state.playerPos;
    final result = session.apply(const Wait());
    expect((result as Accepted).events, [const PlayerWaited()]);
    expect(session.state.playerPos, before);
    expect(session.state.turn, 1);
  });

  test('descend off the stairs is rejected and not logged', () {
    final result = session.apply(const Descend());
    expect(result, isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.notOnStairs));
    expect(session.state.turn, 0);
    expect(session.log, isEmpty);
  });

  test('log keeps accepted actions in order', () {
    session.apply(const Move(Direction.e));
    session.apply(const Descend());
    session.apply(const Wait());
    expect(session.log, [const Move(Direction.e), const Wait()]);
  });

  test('spawned monsters are sorted by id and never share a cell over 100 waits', () {
    final s = GameSession.start(3);
    expect(s.state.monsters, isNotEmpty);
    for (var t = 0; t < 100; t++) {
      s.apply(const Wait());
      final ms = s.state.monsters;
      expect([for (final m in ms) m.id], [for (final m in ms) m.id]..sort());
      expect({for (final m in ms) m.pos}.length, ms.length);
      expect(ms.any((m) => m.pos == s.state.playerPos), isFalse);
    }
  });

  test('a monster that sees the player gets closer after a wait', () {
    const w = FloorMap.width;
    for (var seed = 0; seed < 50; seed++) {
      final s = GameSession.start(seed);
      final target = s.state.monsters.first;
      final path = Bfs.distances(s.state.map, target.pos);
      // Идём к монстру по BFS, пока он не окажется в поле зрения дальше 2 клеток.
      for (var t = 0; t < 200; t++) {
        final st = s.state;
        final m = st.monsters.firstWhere((x) => x.id == target.id);
        final dist = m.pos.chebyshev(st.playerPos);
        if (st.visible[m.pos.y * w + m.pos.x] == 1) {
          if (dist <= 2) break;
          s.apply(const Wait());
          final after = s.state.monsters.firstWhere((x) => x.id == target.id).pos.chebyshev(s.state.playerPos);
          expect(after, lessThan(dist), reason: 'seed $seed');
          return;
        }
        final here = path[st.playerPos.y * w + st.playerPos.x];
        final step = Direction.values.firstWhere((d) {
          final n = st.playerPos + d;
          return st.map.isWalkable(n) && path[n.y * w + n.x] == here - 1;
        });
        s.apply(Move(step));
      }
    }
    fail('no seed produced a visible monster within reach');
  });

  group('combat', () {
    const w = FloorMap.width;

    /// Идёт к первому монстру, пока он не станет соседним; null, если забег закончился раньше.
    GameSession? approach(int seed) {
      final s = GameSession.start(seed);
      final id = s.state.monsters.first.id;
      final path = Bfs.distances(s.state.map, s.state.monsters.first.pos);
      for (var t = 0; t < 300; t++) {
        final st = s.state;
        if (st.status != RunStatus.playing) return null;
        final m = st.monsters.where((x) => x.id == id).firstOrNull;
        if (m == null) return null;
        if (m.pos.chebyshev(st.playerPos) == 1) return s;
        final here = path[st.playerPos.y * w + st.playerPos.x];
        final step = Direction.values.firstWhere((d) {
          final n = st.playerPos + d;
          return st.map.isWalkable(n) && path[n.y * w + n.x] == here - 1;
        });
        s.apply(Move(step));
      }
      return null;
    }

    Direction toward(GameState st, Monster m) => Direction.values.firstWhere((d) => st.playerPos + d == m.pos);

    test('moving into a monster attacks it: no movement, damage matches hp loss', () {
      for (var seed = 0; seed < 50; seed++) {
        final s = approach(seed);
        if (s == null) continue;
        final m = s.state.monsters.first;
        final pos = s.state.playerPos;
        final hp = m.hp;
        final events = (s.apply(Move(toward(s.state, m))) as Accepted).events;
        final attack = events.first as PlayerAttacked;
        expect(attack.target, m.kind);
        expect(s.state.playerPos, pos);
        if (attack.hit) {
          expect(attack.damage, inInclusiveRange(Player.damageMin, Player.damageMax));
          expect(m.hp, hp - attack.damage);
        } else {
          expect(attack.damage, 0);
          expect(m.hp, hp);
        }
        return;
      }
      fail('no seed reached a monster');
    });

    test('player attack rolls are deterministic for a seed', () {
      for (var seed = 0; seed < 50; seed++) {
        final s = approach(seed);
        if (s == null) continue;
        final m = s.state.monsters.first;
        // Монстры в approach уже могли бить, поэтому сверяем только бросок относительно двойника сессии.
        final twin = approach(seed)!;
        final a = (s.apply(Move(toward(s.state, m))) as Accepted).events.first;
        final b = (twin.apply(Move(toward(twin.state, twin.state.monsters.first))) as Accepted).events.first;
        expect((a as PlayerAttacked).hit, (b as PlayerAttacked).hit);
        expect(a.damage, b.damage);
        return;
      }
      fail('no seed reached a monster');
    });

    test('hp <= 0 removes the monster, emits MonsterKilled and grows killed', () {
      for (var seed = 0; seed < 50; seed++) {
        final s = approach(seed);
        if (s == null) continue;
        final m = s.state.monsters.first;
        for (var t = 0; t < 50 && s.state.status == RunStatus.playing; t++) {
          final events = (s.apply(Move(toward(s.state, m))) as Accepted).events;
          if (events.any((e) => e is MonsterKilled)) {
            expect(events.whereType<MonsterKilled>().single.kind, m.kind);
            expect(s.state.killed, [m.kind]);
            expect(s.state.monsters.any((x) => x.id == m.id), isFalse);
            expect(s.state.score, m.kind.points);
            return;
          }
        }
      }
      fail('no monster was killed');
    });

    test('waiting next to a monster until hp runs out: PlayerDied, dead, cause set, nobody acts after', () {
      for (var seed = 0; seed < 50; seed++) {
        final s = approach(seed);
        if (s == null) continue;
        for (var t = 0; t < 500 && s.state.status == RunStatus.playing; t++) {
          final hp = s.state.playerHp;
          final events = (s.apply(const Wait()) as Accepted).events;
          final attacks = events.whereType<MonsterAttacked>().where((e) => e.hit);
          expect(s.state.playerHp, hp - attacks.fold(0, (a, e) => a + e.damage));
        }
        expect(s.state.status, RunStatus.dead);
        expect(s.state.playerHp, lessThanOrEqualTo(0));
        expect(s.state.causeOfDeath, isNotNull);
        final last = s.log.length;
        final result = s.apply(const Wait());
        expect(result, isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.runOver));
        expect(s.log.length, last);
        return;
      }
      fail('no seed reached a monster');
    });

    test('the killer is the last attacker and the death turn ends with PlayerDied', () {
      final s = approach(1) ?? approach(2) ?? approach(3)!;
      List<GameEvent> events = const [];
      while (s.state.status == RunStatus.playing) {
        events = (s.apply(const Wait()) as Accepted).events;
      }
      final died = events.last as PlayerDied;
      expect(s.state.causeOfDeath, died.killer);
      expect(events.whereType<PlayerDied>().length, 1);
      expect((events[events.length - 2] as MonsterAttacked).attacker, died.killer);
    });

    test('on the death turn monsters after the killer do not act', () {
      // Нужен ход смерти, в котором монстр с id больше убийцы иначе шагнул бы (ИИ вернул бы шаг).
      for (var seed = 0; seed < 300; seed++) {
        final s = approach(seed);
        if (s == null) continue;
        while (s.state.status == RunStatus.playing) {
          final st = s.state;
          final before = {for (final m in st.monsters) m.id: m.pos};
          final wouldStep = {
            for (final m in st.monsters)
              if (MonsterAi.decide(m, map: st.map, player: st.playerPos, visible: st.visible, monsters: st.monsters)
                  is MonsterSteps)
                m.id,
          };
          final events = (s.apply(const Wait()) as Accepted).events;
          if (s.state.status != RunStatus.dead) continue;
          final killerId = st.monsters
              .where((m) => m.pos.chebyshev(st.playerPos) == 1)
              .lastWhere((m) => m.kind == events.whereType<MonsterAttacked>().last.attacker)
              .id;
          final followers = [
            for (final id in wouldStep)
              if (id > killerId) id,
          ];
          if (followers.isEmpty) break;
          for (final id in followers) {
            final now = s.state.monsters.firstWhere((m) => m.id == id).pos;
            expect(now, before[id], reason: 'seed $seed monster $id moved after the player died');
          }
          return;
        }
      }
      fail('no seed with a follower that would step on the death turn');
    });

    test('any action after descending is rejected with runOver', () {
      final s = GameSession.start(1);
      final path = Bfs.distances(s.state.map, s.state.map.stairs);
      while (s.state.playerPos != s.state.map.stairs && s.state.status == RunStatus.playing) {
        final here = path[s.state.playerPos.y * w + s.state.playerPos.x];
        s.apply(
          Move(
            Direction.values.firstWhere((d) {
              final n = s.state.playerPos + d;
              return s.state.map.isWalkable(n) && path[n.y * w + n.x] == here - 1;
            }),
          ),
        );
      }
      expect(s.state.status, RunStatus.playing, reason: "died on the way to the stairs");
      s.apply(const Descend());
      expect(s.state.status, RunStatus.escaped);
      expect(s.state.score, 100 + s.state.killed.fold(0, (a, k) => a + k.points));
      for (final a in const [Wait(), Move(Direction.e), Descend()]) {
        expect(s.apply(a), isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.runOver));
      }
    });
  });
}
