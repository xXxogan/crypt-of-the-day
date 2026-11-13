import '../core/xorshift32.dart';
import '../entities/monster_kind.dart';
import '../entities/player.dart';

typedef AttackRoll = ({bool hit, int damage});

abstract final class Combat {
  /// Порядок бросков зафиксирован контрактом: попадание, затем урон (только при попадании).
  static AttackRoll roll(Xorshift32 combat, {required int toHit, required int damageMin, required int damageMax}) {
    if (combat.nextInt(100) >= toHit) return (hit: false, damage: 0);
    return (hit: true, damage: combat.range(damageMin, damageMax));
  }

  static AttackRoll playerAttack(Xorshift32 combat) =>
      roll(combat, toHit: Player.toHit, damageMin: Player.damageMin, damageMax: Player.damageMax);

  static AttackRoll monsterAttack(Xorshift32 combat, MonsterKind kind) =>
      roll(combat, toHit: kind.toHit, damageMin: kind.damageMin, damageMax: kind.damageMax);
}
