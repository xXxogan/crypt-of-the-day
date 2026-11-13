import '../geo/pos.dart';

final class Player {
  Player(this.pos) : hp = maxHp;

  static const maxHp = 20;
  static const damageMin = 2;
  static const damageMax = 4;
  static const toHit = 80;

  Pos pos;
  int hp;
}
