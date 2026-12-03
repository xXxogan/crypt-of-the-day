import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';

enum WallFixture { torch, banner }

enum PassageEdge {
  east(1, 0),
  south(0, 1),
  west(-1, 0),
  north(0, -1);

  const PassageEdge(this.dx, this.dy);

  final int dx;
  final int dy;

  int get mask => 1 << index;
}

typedef SceneCell = ({
  Pos pos,
  Tile tile,
  bool dim,
  bool tall,
  int variation,
  bool rightFace,
  WallFixture? fixture,
  int thresholdEdges,
  int corridorEdges,
});
typedef SceneActor = ({Pos pos, MonsterKind? kind, int phase});
typedef FieldScene = ({List<SceneCell> cells, List<SceneActor> actors});

abstract final class ScreenBuilder {
  /// Snapshot in painter's order. The engine mutates its state in place on the next turn.
  static FieldScene build(GameState state) {
    const w = FloorMap.width;
    const h = FloorMap.height;
    final cells = <SceneCell>[];
    final actors = <SceneActor>[(pos: state.playerPos, kind: null, phase: 0)];
    final roomCells = Uint8List(w * h);
    for (final room in state.map.rooms) {
      for (var y = room.y; y < room.y + room.h; y++) {
        roomCells.fillRange(y * w + room.x, y * w + room.x + room.w, 1);
      }
    }

    bool knownFloor(int x, int y) {
      if (x < 0 || x >= w || y < 0 || y >= h) return false;
      final i = y * w + x;
      return state.explored[i] != 0 && state.map.tiles[i] != Tile.wall.index;
    }

    for (var depth = 0; depth < w + h - 1; depth++) {
      final lastX = math.min(w - 1, depth);
      for (var x = math.max(0, depth - h + 1); x <= lastX; x++) {
        final y = depth - x;
        final index = y * w + x;
        if (state.explored[index] == 0) continue;
        final tile = Tile.values[state.map.tiles[index]];
        final dim = state.visible[index] == 0;
        var thresholdEdges = 0;
        var corridorEdges = 0;
        if (tile != Tile.wall && state.map.rooms.isNotEmpty) {
          for (final edge in PassageEdge.values) {
            final nx = x + edge.dx;
            final ny = y + edge.dy;
            if (!knownFloor(nx, ny)) continue;
            if (roomCells[index] == 0) {
              corridorEdges |= edge.mask;
            } else if (roomCells[ny * w + nx] == 0) {
              thresholdEdges |= edge.mask;
            }
          }
        }
        final rightOpen = tile == Tile.wall && knownFloor(x + 1, y);
        final leftOpen = tile == Tile.wall && knownFloor(x, y + 1);
        final tall =
            (rightOpen || leftOpen) && !(knownFloor(x - 1, y) || knownFloor(x, y - 1) || knownFloor(x - 1, y - 1));
        final variation = (x * 17 + y * 29 + x * y * 3) & 15;
        final slot = (x + y * 5) % 7;
        final fixture = tall && !dim
            ? switch (slot) {
                0 => WallFixture.torch,
                3 => WallFixture.banner,
                _ => null,
              }
            : null;
        cells.add((
          pos: Pos(x, y),
          tile: tile,
          dim: dim,
          tall: tall,
          variation: variation,
          rightFace: rightOpen && (!leftOpen || variation.isOdd),
          fixture: fixture,
          thresholdEdges: thresholdEdges,
          corridorEdges: corridorEdges,
        ));
      }
    }
    for (final monster in state.monsters) {
      final pos = monster.pos;
      if (state.visible[pos.y * w + pos.x] != 0) {
        actors.add((pos: pos, kind: monster.kind, phase: monster.id + 1));
      }
    }
    actors.sort((a, b) {
      final depth = (a.pos.x + a.pos.y).compareTo(b.pos.x + b.pos.y);
      return depth == 0 ? a.pos.x.compareTo(b.pos.x) : depth;
    });
    return (cells: cells, actors: actors);
  }
}
