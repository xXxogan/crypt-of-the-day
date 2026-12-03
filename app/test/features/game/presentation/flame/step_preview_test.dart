import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/features/game/presentation/flame/crypt_game.dart';
import 'package:flame/game.dart' show Vector2;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('holding a direction previews the adjoining tile without spending a turn', () {
    final actions = <GameAction>[];
    final run = GameSession.start(42);
    final game = CryptGame(onAction: actions.add)..show(run.state, 0);
    final east = run.state.playerPos + Direction.e;

    game.previewMove(Direction.e);
    expect(game.stepPreview?.pos, east);
    expect(game.stepPreview?.blocked, isFalse);
    expect(actions, isEmpty);
    expect(run.state.turn, 0);

    game.previewMove(null);
    expect(game.stepPreview, isNull);
  });

  test('tap submits once and keeps a visible cue briefly, even with reduced motion', () {
    final run = GameSession.start(42);
    final actions = <GameAction>[];
    final game = CryptGame(onAction: actions.add)
      ..show(run.state, 0)
      ..reduceMotion = true;
    const action = Move(Direction.e);

    game.act(action);
    expect(actions, [action]);
    expect(game.stepPreview?.pos, run.state.playerPos + Direction.e);

    game.update(.5);
    expect(game.stepPreview, isNull);
  });

  test('viewport resize clears an in-progress direction preview', () {
    final run = GameSession.start(42);
    final game = CryptGame(onAction: (_) {})..show(run.state, 0);
    game.onGameResize(Vector2(390, 800));
    game.previewMove(Direction.e);
    expect(game.stepPreview, isNotNull);
    game.onGameResize(Vector2(390, 800));
    expect(game.stepPreview, isNotNull);
    game.onGameResize(Vector2(844, 390));
    expect(game.stepPreview, isNull);
  });

  test('preview never discloses obscured tiles', () {
    final run = GameSession.start(42);
    final game = CryptGame(onAction: (_) {})..show(run.state, 0);
    final east = run.state.playerPos + Direction.e;
    run.state.visible[east.y * FloorMap.width + east.x] = 0;

    game.previewMove(Direction.e);
    expect(game.stepPreview, isNull);
  });
}
