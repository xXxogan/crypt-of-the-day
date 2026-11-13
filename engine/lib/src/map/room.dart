import '../geo/pos.dart';

final class Room {
  const Room(this.x, this.y, this.w, this.h);

  final int x;
  final int y;
  final int w;
  final int h;

  Pos get center => Pos(x + w ~/ 2, y + h ~/ 2);
}
