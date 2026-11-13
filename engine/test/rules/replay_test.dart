import 'package:crypt_engine/crypt_engine.dart';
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
  group('replay', () {
    test('replay of the log gives the same hash as the live session', () {
      for (var seed = 0; seed < 6; seed++) {
        final live = _played(seed, 120);
        final again = GameSession.replay(seed, live.log);
        expect(again.stateHash(), live.stateHash());
        expect(again.log, orderedEquals(live.log));
      }
    });

    test('replay of a run ending in death matches', () {
      GameSession? dead;
      for (var seed = 0; seed < 60 && dead == null; seed++) {
        dead = _deadSession(seed);
      }
      final seed = dead!.state.daySeed;
      expect(GameSession.replay(seed, dead.log).stateHash(), dead.stateHash());
    });

    test('rejected action throws FormatException naming the step', () {
      expect(
        () => GameSession.replay(1, const [Wait(), Descend()]),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('1'))),
      );
    });

    test('actions after the run is over are rejected', () {
      final dead = _deadSession(_firstDeadSeed())!;
      expect(() => GameSession.replay(dead.state.daySeed, [...dead.log, const Wait()]), throwsFormatException);
    });
  });
}

int _firstDeadSeed() {
  for (var seed = 0; seed < 60; seed++) {
    if (_deadSession(seed) != null) return seed;
  }
  throw StateError('no seed produced a death');
}
