import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/core/xorshift32.dart';
import 'package:crypt_engine/src/rules/monster_spawner.dart';
import 'package:test/test.dart';

const _seed = 1;

int _index(Pos pos) => pos.y * FloorMap.width + pos.x;

GameSession _start([int seed = _seed]) => GameSession.start(seed);

void _walkToward(GameSession session, Pos target, {bool stopAtAdjacentMonster = false}) {
  final state = session.state;
  final distances = Bfs.distances(state.map, target);
  while (state.playerPos != target && state.status == RunStatus.playing && state.turn < 500) {
    if (stopAtAdjacentMonster && state.monsters.any((monster) => monster.pos.chebyshev(state.playerPos) == 1)) {
      return;
    }
    final distance = distances[_index(state.playerPos)];
    final step = Direction.values.firstWhere((direction) {
      final next = state.playerPos + direction;
      return state.map.isWalkable(next) && distances[_index(next)] == distance - 1;
    });
    expect(session.apply(Move(step)), isA<Accepted>());
  }
}

void _walkToGoal(GameSession session) {
  final state = session.state;
  final target = state.map.goal;
  _walkToward(session, target);
  expect(state.status, RunStatus.playing);
  expect(state.playerPos, target);
}

void main() {
  test('the first floor has a healing vial and the goal remains a stair', () {
    final session = _start();
    expect(session.state.vial, isNotNull);
    expect(session.state.map.at(session.state.vial!), Tile.floor);
    expect(session.state.map.at(session.state.map.goal), Tile.stairsDown);
  });

  test('exit actions at the entrance are rejected without spending a turn', () {
    final session = _start();
    final before = session.serialize();
    expect(session.apply(const Descend()), isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.notOnStairs));
    expect(
      session.apply(const Finish()),
      isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.notAtCampfire),
    );
    expect(session.serialize(), before);
    expect(session.log, isEmpty);
  });

  test('descending preserves the run and starts floor 2 from its fresh seeded state', () {
    const seed = 0;
    final session = _start(seed);
    _walkToGoal(session);
    final state = session.state;
    final hp = state.playerHp;
    final turn = state.turn;
    final killed = state.killed;
    final score = state.score;
    final oldMap = state.map;
    expect(hp, lessThan(Player.maxHp));
    expect(killed, isNotEmpty);

    final result = session.apply(const Descend()) as Accepted;
    expect(result.events, [const PlayerDescended()]);
    expect(state.floorNumber, 2);
    expect(state.status, RunStatus.playing);
    expect(state.floorsCompleted, 1);
    expect(state.playerPos, state.map.entrance);
    expect(state.playerHp, hp);
    expect(state.turn, turn + 1);
    expect(state.killed, killed);
    expect(state.score, score + 100);
    expect(state.map.tiles, isNot(oldMap.tiles));
    expect(state.map.at(state.map.goal), Tile.campfire);
    expect(state.map.isWalkable(state.map.goal), isTrue);
    final freshFov = Uint8List(FloorMap.width * FloorMap.height);
    Fov.compute(state.map, state.map.entrance, freshFov);
    expect(state.visible, freshFov);
    expect(state.explored, freshFov);

    final floorSeed = Seeds.floor(seed, 2);
    final map = FloorGenerator.generate(floorSeed);
    final distances = Bfs.distances(state.map, state.map.entrance);
    expect(state.map.goal, map.stairs);
    expect(distances.any((distance) => distance > distances[_index(state.map.goal)]), isFalse);
    final rngMonsters = Xorshift32(Seeds.stream(floorSeed, RngStream.monsters));
    final expectedSpawns = MonsterSpawner.spawn(state.map, rngMonsters);
    expect([for (final m in state.monsters) (m.pos, m.kind)], [for (final m in expectedSpawns) (m.pos, m.kind)]);
    final bytes = ByteData.sublistView(session.serialize());
    expect(bytes.getUint32(40, Endian.little), rngMonsters.state);
    expect(bytes.getUint32(44, Endian.little), Seeds.stream(floorSeed, RngStream.combat));
  });

  test('finishing at the campfire completes both floors and replays to the same bytes', () {
    final session = _start();
    _walkToGoal(session);
    expect(
      session.apply(const Finish()),
      isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.notAtCampfire),
    );
    session.apply(const Descend());
    _walkToGoal(session);
    final state = session.state;
    final turn = state.turn;
    expect(session.apply(const Descend()), isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.notOnStairs));
    expect(state.turn, turn);

    final resumed = GameSession.deserialize(session.serialize());
    expect(resumed.state.map.at(resumed.state.playerPos), Tile.campfire);
    expect(resumed.serialize(), session.serialize());
    expect((session.apply(const Finish()) as Accepted).events, [const PlayerFinished()]);
    expect(state.status, RunStatus.escaped);
    expect(state.floorsCompleted, 2);
    expect(state.turn, turn + 1);
    expect(state.score, 200 + state.killed.fold(0, (sum, kind) => sum + kind.points));
    expect(session.apply(const Wait()), isA<Rejected>().having((r) => r.reason, 'reason', RejectReason.runOver));
    expect(resumed.apply(const Finish()), isA<Accepted>());
    expect(resumed.serialize(), session.serialize());

    final bytes = session.serialize();
    expect(ByteData.sublistView(bytes).getUint32(0, Endian.little), RunRecord.formatVersion);
    expect(GameSession.deserialize(bytes).serialize(), bytes);
    final record = RunRecord.decode(RunRecord(_seed, session.log).encode());
    expect(GameSession.replay(record.daySeed, record.actions).serialize(), bytes);
  });

  test('dying on floor 2 keeps the score for the completed first floor', () {
    final session = _start();
    _walkToGoal(session);
    expect(session.apply(const Descend()), isA<Accepted>());
    final state = session.state;
    final score = state.score;
    _walkToward(session, state.monsters.first.pos, stopAtAdjacentMonster: true);
    expect(state.monsters.any((monster) => monster.pos.chebyshev(state.playerPos) == 1), isTrue);

    List<GameEvent> events = [];
    while (state.status == RunStatus.playing && state.turn < 500) {
      events = (session.apply(const Wait()) as Accepted).events;
    }
    expect(events.last, isA<PlayerDied>().having((event) => event.killer, 'killer', state.causeOfDeath));
    expect(state.status, RunStatus.dead);
    expect(state.floorNumber, 2);
    expect(state.floorsCompleted, 1);
    expect(state.score, score);
    expect(state.causeOfDeath, MonsterKind.orc);
    final bytes = session.serialize();
    expect(GameSession.deserialize(bytes).serialize(), bytes);
    expect(GameSession.replay(_seed, session.log).serialize(), bytes);
  });

  test('snapshots reject floor numbers outside the run', () {
    for (final floorNumber in [0, 3]) {
      final bytes = _start().serialize();
      ByteData.sublistView(bytes).setUint32(8, floorNumber, Endian.little);
      expect(() => GameSession.deserialize(bytes), throwsFormatException);
    }
  });
}
