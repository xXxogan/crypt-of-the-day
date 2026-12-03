import 'dart:typed_data';

import '../geo/pos.dart';
import 'room.dart';
import 'tile.dart';

final class FloorMap {
  FloorMap({required this.tiles, required this.rooms, required this.entrance, required this.stairs})
    : assert(tiles.length == width * height);

  static const width = 80;
  static const height = 40;

  /// Row-major, значения — `Tile.index`.
  final Uint8List tiles;

  /// В порядке генерации; `rooms[0]` — комната входа.
  final List<Room> rooms;
  final Pos entrance;
  final Pos stairs;

  /// Координаты цели этажа: лестницы или костра.
  Pos get goal => stairs;

  bool inBounds(Pos p) => p.x >= 0 && p.y >= 0 && p.x < width && p.y < height;

  Tile at(Pos p) => inBounds(p) ? Tile.values[tiles[p.y * width + p.x]] : Tile.wall;

  bool isWalkable(Pos p) => at(p) != Tile.wall;
}
