import '../geo/direction.dart';

sealed class GameAction {
  const GameAction();

  /// Код в записи забега: 0..7 — Move(Direction.values[code]), 8 — Wait, 9 — Descend.
  int get code;

  static GameAction decode(int code) => switch (code) {
    >= 0 && < 8 => Move(Direction.values[code]),
    8 => const Wait(),
    9 => const Descend(),
    _ => throw FormatException('Unknown action code', code),
  };
}

final class Move extends GameAction {
  const Move(this.direction);

  final Direction direction;

  @override
  int get code => direction.index;

  @override
  bool operator ==(Object other) => other is Move && other.direction == direction;

  @override
  int get hashCode => direction.index;

  @override
  String toString() => 'Move(${direction.name})';
}

final class Wait extends GameAction {
  const Wait();

  @override
  int get code => 8;

  @override
  String toString() => 'Wait';
}

final class Descend extends GameAction {
  const Descend();

  @override
  int get code => 9;

  @override
  String toString() => 'Descend';
}
