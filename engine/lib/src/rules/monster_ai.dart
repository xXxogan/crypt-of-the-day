import 'dart:typed_data';

import '../entities/monster.dart';
import '../geo/direction.dart';
import '../geo/pos.dart';
import '../map/floor_map.dart';

sealed class MonsterMove {
  const MonsterMove();
}

final class MonsterStays extends MonsterMove {
  const MonsterStays();
}

final class MonsterSteps extends MonsterMove {
  const MonsterSteps(this.to);

  final Pos to;
}

final class MonsterAttacks extends MonsterMove {
  const MonsterAttacks();
}

abstract final class MonsterAi {
  /// Видимость берётся из FOV игрока: FOV симметричен, поэтому «игрок видит монстра» ⇔
  /// «монстр видит игрока». Шаг — только если он строго сокращает Чебышёва, иначе монстры
  /// в тесноте топтались бы на месте боком.
  static MonsterMove decide(
    Monster monster, {
    required FloorMap map,
    required Pos player,
    required Uint8List visible,
    required List<Monster> monsters,
  }) {
    if (visible[monster.pos.y * FloorMap.width + monster.pos.x] == 0) return const MonsterStays();
    final current = monster.pos.chebyshev(player);
    if (current == 1) return const MonsterAttacks();

    Pos? best;
    var bestCheb = current;
    var bestEuclid = 0;
    for (final d in Direction.values) {
      final n = monster.pos + d;
      if (!map.isWalkable(n) || n == player || monsters.any((m) => m.pos == n)) continue;
      final cheb = n.chebyshev(player);
      final dx = n.x - player.x;
      final dy = n.y - player.y;
      final euclid = dx * dx + dy * dy;
      // Ничья по Чебышёву решается евклидом (иначе к игроку строго на востоке шли бы по диагонали),
      // затем порядком Direction.
      if (cheb < bestCheb || (best != null && cheb == bestCheb && euclid < bestEuclid)) {
        best = n;
        bestCheb = cheb;
        bestEuclid = euclid;
      }
    }
    return best == null ? const MonsterStays() : MonsterSteps(best);
  }
}
