import '../geo/pos.dart';
import 'monster_kind.dart';

final class Monster {
  Monster({required this.id, required this.kind, required this.pos, required this.hp});

  /// Порядковый номер спавна; монстры ходят по возрастанию id.
  final int id;
  final MonsterKind kind;
  Pos pos;
  int hp;
}
