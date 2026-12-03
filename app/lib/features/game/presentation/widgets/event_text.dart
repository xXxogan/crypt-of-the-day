import 'package:crypt_engine/crypt_engine.dart';

import '../../../../l10n/l10n.dart';

abstract final class EventText {
  /// `null` — событие в журнал не пишется.
  static String? of(AppLocalizations l10n, GameEvent e) => switch (e) {
    PlayerMoved() || PlayerWaited() => null,
    VialPickedUp(:final restoredHp) => restoredHp == 0 ? l10n.eventVialFullHealth : l10n.eventVialHealing(restoredHp),
    PlayerAttacked(:final target, :final hit, :final damage) =>
      hit ? l10n.eventPlayerHit(monster(l10n, target), damage) : l10n.eventPlayerMiss(monster(l10n, target)),
    MonsterAttacked(:final attacker, :final hit, :final damage) =>
      hit
          ? l10n.eventMonsterHit(_capitalized(monster(l10n, attacker)), damage)
          : l10n.eventMonsterMiss(_capitalized(monster(l10n, attacker))),
    MonsterKilled(:final kind) => l10n.eventKilled(_capitalized(monster(l10n, kind))),
    PlayerDied(:final killer) => l10n.eventPlayerDied(_capitalized(monster(l10n, killer))),
    PlayerBumpedWall() => l10n.eventBump,
    PlayerDescended() => l10n.eventDescend,
    PlayerFinished() => l10n.eventFinish,
  };

  static String monster(AppLocalizations l10n, MonsterKind k) => switch (k) {
    .rat => l10n.monsterRat,
    .goblin => l10n.monsterGoblin,
    .orc => l10n.monsterOrc,
  };

  // Имя монстра в ARB — со строчной буквы (оно бывает и в середине фразы); в начале фразы поднимаем здесь.
  static String _capitalized(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
