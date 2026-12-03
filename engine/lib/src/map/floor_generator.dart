import 'dart:typed_data';

import '../core/seeds.dart';
import '../core/xorshift32.dart';
import '../geo/pos.dart';
import 'bfs.dart';
import 'floor_map.dart';
import 'room.dart';
import 'tile.dart';

abstract final class FloorGenerator {
  static const minRooms = 6;
  static const maxRooms = 10;
  static const _placementAttempts = 300;

  static FloorMap generate(int floorSeed, {bool hasCampfire = false}) {
    final rng = Xorshift32(Seeds.stream(floorSeed, RngStream.map));
    while (true) {
      final map = _attempt(rng, hasCampfire ? Tile.campfire : Tile.stairsDown);
      if (map != null) return map;
    }
  }

  /// null — не удалось разместить [minRooms] комнат или карта несвязна; следующая попытка
  /// продолжает тот же поток ГПСЧ, поэтому результат всё равно определяется seed.
  static FloorMap? _attempt(Xorshift32 rng, Tile goalTile) {
    final target = rng.range(minRooms, maxRooms);
    final rooms = <Room>[];
    for (var i = 0; i < _placementAttempts && rooms.length < target; i++) {
      final w = rng.range(4, 10);
      final h = rng.range(3, 7);
      final room = Room(rng.range(1, FloorMap.width - w - 1), rng.range(1, FloorMap.height - h - 1), w, h);
      if (!rooms.any((r) => _tooClose(r, room))) rooms.add(room);
    }
    if (rooms.length < minRooms) return null;

    final tiles = Uint8List(FloorMap.width * FloorMap.height);
    for (final r in rooms) {
      for (var y = r.y; y < r.y + r.h; y++) {
        for (var x = r.x; x < r.x + r.w; x++) {
          tiles[y * FloorMap.width + x] = Tile.floor.index;
        }
      }
    }
    for (var i = 0; i + 1 < rooms.length; i++) {
      _carveCorridor(tiles, rooms[i].center, rooms[i + 1].center, horizontalFirst: rng.nextInt(2) == 0);
    }

    final entrance = rooms.first.center;
    final draft = FloorMap(tiles: tiles, rooms: rooms, entrance: entrance, stairs: entrance);
    final dist = Bfs.distances(draft, entrance);
    var goal = 0;
    for (var i = 0; i < dist.length; i++) {
      if (tiles[i] != Tile.wall.index && dist[i] < 0) return null;
      // Строгое «>»: при равных расстояниях берётся меньший индекс — порядок не зависит от платформы.
      if (dist[i] > dist[goal]) goal = i;
    }
    tiles[goal] = goalTile.index;
    return FloorMap(
      tiles: tiles,
      rooms: List.unmodifiable(rooms),
      entrance: entrance,
      stairs: Pos(goal % FloorMap.width, goal ~/ FloorMap.width),
    );
  }

  /// Пересечение с рамкой в 1 клетку: между комнатами всегда остаётся стена.
  static bool _tooClose(Room a, Room b) =>
      a.x - 1 < b.x + b.w && b.x - 1 < a.x + a.w && a.y - 1 < b.y + b.h && b.y - 1 < a.y + a.h;

  static void _carveCorridor(Uint8List tiles, Pos from, Pos to, {required bool horizontalFirst}) {
    final corner = horizontalFirst ? Pos(to.x, from.y) : Pos(from.x, to.y);
    _carveLine(tiles, from, corner);
    _carveLine(tiles, corner, to);
  }

  static void _carveLine(Uint8List tiles, Pos a, Pos b) {
    final dx = (b.x - a.x).sign;
    final dy = (b.y - a.y).sign;
    var x = a.x;
    var y = a.y;
    while (true) {
      tiles[y * FloorMap.width + x] = Tile.floor.index;
      if (x == b.x && y == b.y) break;
      x += dx;
      y += dy;
    }
  }
}
