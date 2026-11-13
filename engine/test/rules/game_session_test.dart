import 'package:crypt_engine/crypt_engine.dart';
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
}
