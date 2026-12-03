import '../entities/monster_kind.dart';
import '../geo/pos.dart';

sealed class GameEvent {
  const GameEvent();
}

final class PlayerMoved extends GameEvent {
  const PlayerMoved(this.to);

  final Pos to;

  @override
  bool operator ==(Object other) => other is PlayerMoved && other.to == to;

  @override
  int get hashCode => to.hashCode;
}

final class VialPickedUp extends GameEvent {
  const VialPickedUp(this.restoredHp);

  final int restoredHp;
}

final class PlayerBumpedWall extends GameEvent {
  const PlayerBumpedWall();
}

final class PlayerWaited extends GameEvent {
  const PlayerWaited();
}

final class PlayerAttacked extends GameEvent {
  const PlayerAttacked({required this.target, required this.hit, required this.damage});

  final MonsterKind target;
  final bool hit;
  final int damage;
}

final class MonsterAttacked extends GameEvent {
  const MonsterAttacked({required this.attacker, required this.hit, required this.damage});

  final MonsterKind attacker;
  final bool hit;
  final int damage;
}

final class MonsterKilled extends GameEvent {
  const MonsterKilled(this.kind);

  final MonsterKind kind;
}

final class PlayerDied extends GameEvent {
  const PlayerDied(this.killer);

  final MonsterKind killer;
}

final class PlayerDescended extends GameEvent {
  const PlayerDescended();
}

final class PlayerFinished extends GameEvent {
  const PlayerFinished();
}
