import 'direction.dart';

final class Pos {
  const Pos(this.x, this.y);

  final int x;
  final int y;

  Pos operator +(Direction d) => Pos(x + d.dx, y + d.dy);

  int chebyshev(Pos other) {
    final dx = (x - other.x).abs();
    final dy = (y - other.y).abs();
    return dx > dy ? dx : dy;
  }

  @override
  bool operator ==(Object other) => other is Pos && other.x == x && other.y == y;

  @override
  int get hashCode => y * 1024 + x;

  @override
  String toString() => 'Pos($x, $y)';
}
