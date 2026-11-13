enum MonsterKind {
  rat('r', 3, 1, 2, 60, 5, 5),
  goblin('g', 6, 1, 3, 70, 10, 3),
  orc('o', 10, 2, 5, 65, 20, 2);

  const MonsterKind(this.glyph, this.maxHp, this.damageMin, this.damageMax, this.toHit, this.points, this.spawnWeight);

  final String glyph;
  final int maxHp;
  final int damageMin;
  final int damageMax;

  /// Шанс попадания в процентах, 0..100.
  final int toHit;
  final int points;
  final int spawnWeight;
}
