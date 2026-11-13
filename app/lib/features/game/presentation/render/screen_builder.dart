import 'package:crypt_engine/crypt_engine.dart';

import 'ascii_grid.dart';

abstract final class ScreenBuilder {
  static const _space = 0x20;

  static AsciiGrid build(GameState s) {
    const w = FloorMap.width;
    const h = FloorMap.height;
    final grid = AsciiGrid(w, h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * w + x;
        if (s.explored[i] == 0) {
          grid.codes[i] = _space;
          continue;
        }
        final dim = s.visible[i] == 0 ? AsciiGrid.dimBit : 0;
        final (char, color) = switch (s.map.at(Pos(x, y))) {
          Tile.wall => ('#', 7),
          Tile.floor => ('.', 8),
          Tile.stairsDown => ('>', 11),
        };
        grid.set(x, y, char, color | dim);
      }
    }
    for (final m in s.monsters) {
      if (s.visible[m.pos.y * w + m.pos.x] == 1) grid.set(m.pos.x, m.pos.y, m.kind.glyph, _monsterColor(m.kind));
    }
    grid.set(s.playerPos.x, s.playerPos.y, '@', 15);
    return grid;
  }

  static int _monsterColor(MonsterKind kind) => switch (kind) {
    MonsterKind.rat => 3,
    MonsterKind.goblin => 2,
    MonsterKind.orc => 1,
  };
}
