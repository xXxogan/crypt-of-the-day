import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

void main() {
  test('start: player cell visible and explored, far stairs unseen', () {
    final s = GameSession.start(1).state;
    final i = s.playerPos.y * FloorMap.width + s.playerPos.x;
    expect(s.visible[i], 1);
    expect(s.explored[i], 1);
    final st = s.map.stairs.y * FloorMap.width + s.map.stairs.x;
    if (s.map.stairs.chebyshev(s.playerPos) > Fov.radius) expect(s.explored[st], 0);
  });

  test('explored never shrinks and covers everything once visible', () {
    final session = GameSession.start(7);
    final explored = List<int>.of(session.state.explored);
    const walk = [Direction.e, Direction.e, Direction.s, Direction.se, Direction.n, Direction.w, Direction.nw];
    for (var step = 0; step < 60; step++) {
      session.apply(Move(walk[step % walk.length]));
      final s = session.state;
      for (var i = 0; i < explored.length; i++) {
        if (explored[i] == 1) expect(s.explored[i], 1, reason: 'step $step cell $i');
        if (s.visible[i] == 1) expect(s.explored[i], 1, reason: 'step $step cell $i');
      }
      explored.setAll(0, s.explored);
    }
  });
}
