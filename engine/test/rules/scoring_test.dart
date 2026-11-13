import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

final class _FakeState implements GameState {
  _FakeState(this.floorsCompleted, this.killed);

  @override
  final int floorsCompleted;
  @override
  final List<MonsterKind> killed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('descent without kills is 100', () {
    expect(Scoring.score(_FakeState(1, const [])), 100);
  });

  test('rat + orc + descent is 125', () {
    expect(Scoring.score(_FakeState(1, const [MonsterKind.rat, MonsterKind.orc])), 125);
  });

  test('kills without descent count points only', () {
    expect(Scoring.score(_FakeState(0, const [MonsterKind.goblin])), 10);
  });

  test('empty run is 0', () {
    expect(Scoring.score(_FakeState(0, const [])), 0);
  });
}
