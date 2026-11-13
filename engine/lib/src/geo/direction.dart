/// Порядок значений входит в формат записи забега (код 0..7) — не менять.
enum Direction {
  n(0, -1),
  ne(1, -1),
  e(1, 0),
  se(1, 1),
  s(0, 1),
  sw(-1, 1),
  w(-1, 0),
  nw(-1, -1);

  const Direction(this.dx, this.dy);

  final int dx;
  final int dy;
}
