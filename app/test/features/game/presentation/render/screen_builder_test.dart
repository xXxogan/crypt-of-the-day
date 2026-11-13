import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/features/game/presentation/render/ascii_grid.dart';
import 'package:crypt_of_the_day/features/game/presentation/render/screen_builder.dart';
import 'package:flutter_test/flutter_test.dart';

const _w = FloorMap.width;
const _cells = FloorMap.width * FloorMap.height;

class _State implements GameState {
  _State({required this.map, required this.playerPos, this.monsters = const []});

  @override
  final FloorMap map;
  @override
  final Pos playerPos;
  @override
  final List<Monster> monsters;
  @override
  final Uint8List visible = Uint8List(_cells);
  @override
  final Uint8List explored = Uint8List(_cells);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

int _i(Pos p) => p.y * _w + p.x;

void main() {
  // Комната 6×4 в (10, 10), лестница в (14, 12); игрок в (11, 11).
  late _State state;

  setUp(() {
    final tiles = Uint8List(_cells);
    for (var y = 10; y < 14; y++) {
      for (var x = 10; x < 16; x++) {
        tiles[y * _w + x] = Tile.floor.index;
      }
    }
    tiles[_i(const Pos(14, 12))] = Tile.stairsDown.index;
    final map = FloorMap(tiles: tiles, rooms: const [], entrance: const Pos(11, 11), stairs: const Pos(14, 12));
    state = _State(
      map: map,
      playerPos: const Pos(11, 11),
      monsters: [
        Monster(id: 0, kind: MonsterKind.rat, pos: const Pos(13, 11), hp: 3),
        Monster(id: 1, kind: MonsterKind.orc, pos: const Pos(15, 13), hp: 10),
      ],
    );
  });

  void see(Pos p) {
    state.visible[_i(p)] = 1;
    state.explored[_i(p)] = 1;
  }

  String char(AsciiGrid g, Pos p) => String.fromCharCode(g.codes[_i(p)]);

  test('grid has map size', () {
    final g = ScreenBuilder.build(state);
    expect((g.width, g.height), (FloorMap.width, FloorMap.height));
  });

  test('visible cells: @ white, > yellow, # grey, . dark grey, rat brown', () {
    for (final p in const [Pos(11, 11), Pos(14, 12), Pos(9, 9), Pos(12, 12), Pos(13, 11)]) {
      see(p);
    }
    final g = ScreenBuilder.build(state);
    expect((char(g, const Pos(11, 11)), g.colors[_i(const Pos(11, 11))]), ('@', 15));
    expect((char(g, const Pos(14, 12)), g.colors[_i(const Pos(14, 12))]), ('>', 11));
    expect((char(g, const Pos(9, 9)), g.colors[_i(const Pos(9, 9))]), ('#', 7));
    expect((char(g, const Pos(12, 12)), g.colors[_i(const Pos(12, 12))]), ('.', 8));
    expect((char(g, const Pos(13, 11)), g.colors[_i(const Pos(13, 11))]), ('r', 3));
  });

  test('explored but not visible is dimmed, monsters there are hidden', () {
    state.explored[_i(const Pos(12, 12))] = 1;
    state.explored[_i(const Pos(15, 13))] = 1;
    final g = ScreenBuilder.build(state);
    expect(char(g, const Pos(12, 12)), '.');
    expect(g.colors[_i(const Pos(12, 12))], 8 | AsciiGrid.dimBit);
    expect(char(g, const Pos(15, 13)), '.');
  });

  test('unexplored is blank', () {
    final g = ScreenBuilder.build(state);
    expect(char(g, const Pos(9, 9)), ' ');
    expect(char(g, const Pos(14, 12)), ' ');
  });
}
