import 'dart:typed_data';

import '../core/seeds.dart';
import '../core/xorshift32.dart';
import '../entities/monster.dart';
import '../entities/monster_kind.dart';
import '../entities/player.dart';
import '../fov/fov.dart';
import '../geo/pos.dart';
import '../map/floor_generator.dart';
import '../map/floor_map.dart';
import '../map/tile.dart';
import 'action_result.dart';
import 'game_action.dart';
import 'game_event.dart';
import 'game_state.dart';
import 'monster_ai.dart';
import 'monster_spawner.dart';
import 'run_status.dart';

final class GameSession {
  GameSession._(this._state);

  factory GameSession.start(int daySeed) {
    final floorSeed = Seeds.floor(daySeed, 1);
    final map = FloorGenerator.generate(floorSeed);
    final rngMonsters = Xorshift32(Seeds.stream(floorSeed, RngStream.monsters));
    final monsters = MonsterSpawner.spawn(map, rngMonsters);
    return GameSession._(
      _SessionState(
        daySeed: daySeed,
        map: map,
        player: Player(map.entrance),
        monsterList: monsters,
        rngMonsters: rngMonsters,
      ),
    );
  }

  final _SessionState _state;
  final List<GameAction> _log = [];

  GameState get state => _state;

  List<GameAction> get log => List.unmodifiable(_log);

  ActionResult apply(GameAction action) {
    if (_state.status != RunStatus.playing) return const Rejected(RejectReason.runOver);
    final List<GameEvent> events;
    switch (action) {
      case Move(:final direction):
        final target = _state.player.pos + direction;
        // Атака шагом в монстра — T-05; до неё монстр для игрока как стена.
        if (_state.map.isWalkable(target) && !_state.monsterList.any((m) => m.pos == target)) {
          _state.player.pos = target;
          events = [PlayerMoved(target)];
        } else {
          events = const [PlayerBumpedWall()];
        }
      case Wait():
        events = const [PlayerWaited()];
      case Descend():
        if (_state.map.at(_state.player.pos) != Tile.stairsDown) {
          return const Rejected(RejectReason.notOnStairs);
        }
        _state.status = RunStatus.escaped;
        _state.floorsCompleted = 1;
        events = const [PlayerDescended()];
    }
    _state.updateVision();
    if (_state.status == RunStatus.playing) _monstersAct();
    _state.turn += 1;
    _log.add(action);
    return Accepted(events);
  }

  void _monstersAct() {
    final monsters = _state.monsterList;
    for (final m in monsters) {
      final move = MonsterAi.decide(
        m,
        map: _state.map,
        player: _state.player.pos,
        visible: _state.visible,
        monsters: monsters,
      );
      if (move is MonsterSteps) m.pos = move.to;
    }
  }
}

final class _SessionState implements GameState {
  _SessionState({
    required this.daySeed,
    required this.map,
    required this.player,
    required this.monsterList,
    required this.rngMonsters,
  }) : visible = Uint8List(FloorMap.width * FloorMap.height),
       explored = Uint8List(FloorMap.width * FloorMap.height) {
    updateVision();
  }

  @override
  final int daySeed;
  @override
  final FloorMap map;
  final Player player;
  @override
  final Uint8List visible;
  @override
  final Uint8List explored;

  /// Всегда по возрастанию id: в этом порядке монстры ходят.
  final List<Monster> monsterList;
  final Xorshift32 rngMonsters;
  final List<MonsterKind> _killed = [];

  @override
  int turn = 0;
  @override
  RunStatus status = RunStatus.playing;
  @override
  int floorsCompleted = 0;

  void updateVision() {
    Fov.compute(map, player.pos, visible);
    for (var i = 0; i < visible.length; i++) {
      explored[i] |= visible[i];
    }
  }

  @override
  int get floorNumber => 1;
  @override
  MonsterKind? get causeOfDeath => null;
  @override
  Pos get playerPos => player.pos;
  @override
  int get playerHp => player.hp;
  @override
  List<Monster> get monsters => List.unmodifiable(monsterList);
  @override
  List<MonsterKind> get killed => List.unmodifiable(_killed);
  @override
  int get score => 100 * floorsCompleted;
}
