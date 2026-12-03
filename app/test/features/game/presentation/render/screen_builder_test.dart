import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';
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
    final map = FloorMap(
      tiles: tiles,
      rooms: const [Room(10, 10, 6, 4)],
      entrance: const Pos(11, 11),
      stairs: const Pos(14, 12),
    );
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

  test('keeps terrain beneath actors and skips unexplored cells', () {
    see(state.playerPos);
    see(const Pos(13, 11));
    see(const Pos(14, 12));
    final scene = ScreenBuilder.build(state);
    expect(scene.cells.map((c) => c.pos), [state.playerPos, const Pos(13, 11), const Pos(14, 12)]);
    expect(scene.cells.first.tile, Tile.floor);
    expect(scene.cells.last.tile, Tile.stairsDown);
    expect(scene.actors.map((a) => a.kind), [null, MonsterKind.rat]);
  });

  test('remembered floor is dim and has neither monster nor shadow', () {
    final pos = state.monsters.last.pos;
    state.explored[_i(pos)] = 1;
    final scene = ScreenBuilder.build(state);
    expect(scene.cells.single.dim, isTrue);
    expect(scene.actors.map((a) => a.pos), [state.playerPos]);
  });

  test('wall fixtures animate only inside the visible area', () {
    const wall = Pos(11, 9);
    see(wall);
    see(const Pos(11, 10));
    SceneCell wallCell() => ScreenBuilder.build(state).cells.firstWhere((c) => c.pos == wall);
    expect(wallCell().fixture, WallFixture.torch);
    expect(wallCell().rightFace, isFalse);
    see(const Pos(9, 10));
    see(const Pos(10, 10));
    final sideWall = ScreenBuilder.build(state).cells.firstWhere((cell) => cell.pos == const Pos(9, 10));
    expect(sideWall.fixture, WallFixture.banner);
    expect(sideWall.rightFace, isTrue);
    state.visible[_i(wall)] = 0;
    expect(wallCell().dim, isTrue);
    expect(wallCell().fixture, isNull);
  });

  test('wall behind explored floor is tall, wall in front stays low', () {
    for (final pos in const [Pos(9, 11), Pos(10, 11), Pos(15, 11), Pos(16, 11)]) {
      see(pos);
    }
    final cells = ScreenBuilder.build(state).cells;
    expect(cells.firstWhere((c) => c.pos == const Pos(9, 11)).tall, isTrue);
    expect(cells.firstWhere((c) => c.pos == const Pos(16, 11)).tall, isFalse);
  });

  test('thresholds mark explored walkable edges leading out of rooms', () {
    const exits = [
      (Pos(15, 11), Pos(16, 11), PassageEdge.east),
      (Pos(12, 13), Pos(12, 14), PassageEdge.south),
      (Pos(10, 12), Pos(9, 12), PassageEdge.west),
      (Pos(13, 10), Pos(13, 9), PassageEdge.north),
    ];
    const wall = Pos(11, 9);
    see(wall);
    see(const Pos(11, 10));
    for (final (room, corridor, _) in exits) {
      see(room);
      state.map.tiles[_i(corridor)] = Tile.floor.index;
    }

    expect(ScreenBuilder.build(state).cells.where((cell) => cell.thresholdEdges != 0), isEmpty);

    for (final (_, corridor, _) in exits) {
      see(corridor);
    }
    final cells = ScreenBuilder.build(state).cells;
    expect(
      {
        for (final cell in cells)
          if (cell.thresholdEdges != 0) cell.pos: cell.thresholdEdges,
      },
      {for (final (room, _, edge) in exits) room: edge.mask},
    );
  });

  test('corridor paving follows known floor around a turn and remains dim in memory', () {
    const corner = Pos(16, 11);
    const turn = Pos(16, 12);
    const unexplored = Pos(17, 11);
    see(const Pos(15, 11));
    for (final pos in [corner, turn, unexplored]) {
      state.map.tiles[_i(pos)] = Tile.floor.index;
    }
    state.explored[_i(corner)] = 1;
    see(turn);

    final cells = ScreenBuilder.build(state).cells;
    final corridor = cells.firstWhere((cell) => cell.pos == corner);
    expect(corridor.dim, isTrue);
    expect(corridor.corridorEdges, PassageEdge.west.mask | PassageEdge.south.mask);
    expect(cells.any((cell) => cell.pos == unexplored), isFalse);
  });
}
