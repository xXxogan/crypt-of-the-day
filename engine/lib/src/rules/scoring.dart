import 'game_state.dart';

abstract final class Scoring {
  /// 100 × floorsCompleted + Σ points убитых.
  static int score(GameState s) {
    var total = 100 * s.floorsCompleted;
    for (final kind in s.killed) {
      total += kind.points;
    }
    return total;
  }
}
