import 'dart:typed_data';

import '../core/fnv1a32.dart';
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
import 'combat.dart';
import 'game_action.dart';
import 'game_event.dart';
import 'game_state.dart';
import 'monster_ai.dart';
import 'monster_spawner.dart';
import 'run_status.dart';
import 'state_codec.dart';
import 'scoring.dart';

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
        rngCombat: Xorshift32(Seeds.stream(floorSeed, RngStream.combat)),
      ),
    );
  }

  final _SessionState _state;
  final List<GameAction> _log = [];

  GameState get state => _state;

  List<GameAction> get log => List.unmodifiable(_log);

  Uint8List serialize() => StateCodec.encode(
    SessionSnapshot(
      daySeed: _state.daySeed,
      floorNumber: _state.floorNumber,
      turn: _state.turn,
      status: _state.status,
      causeOfDeath: _state.deathCause,
      playerPos: _state.player.pos,
      playerHp: _state.player.hp,
      floorsCompleted: _state.floorsCompleted,
      rngMonstersState: _state.rngMonsters.state,
      rngCombatState: _state.rngCombat.state,
      killed: _state.killedKinds,
      monsters: _state.monsterList,
      tiles: _state.map.tiles,
      explored: _state.explored,
    ),
  );

  int stateHash() => Fnv1a32.ofBytes(serialize());

  /// Каждое действие должно быть принято, иначе запись испорчена: `FormatException` с номером шага.
  static GameSession replay(int daySeed, List<GameAction> actions) {
    final session = GameSession.start(daySeed);
    for (var i = 0; i < actions.length; i++) {
      final result = session.apply(actions[i]);
      if (result is Rejected) {
        throw FormatException('Action $i (${actions[i]}) rejected: ${result.reason.name}', actions, i);
      }
    }
    return session;
  }

  /// Карту не читаем из байтов, а перегенерируем по seed и сверяем побайтно: так подмена тайлов не пройдёт.
  /// У восстановленной сессии [log] пуст: журнал действий в формат не входит.
  static GameSession deserialize(Uint8List bytes) {
    final snap = StateCodec.decode(bytes);
    if (snap.floorNumber != 1) throw FormatException('Unsupported floor number', snap.floorNumber);
    if (snap.rngMonstersState == 0 || snap.rngCombatState == 0) {
      throw const FormatException('Zero rng state');
    }
    final generated = FloorGenerator.generate(Seeds.floor(snap.daySeed, snap.floorNumber));
    for (var i = 0; i < generated.tiles.length; i++) {
      if (generated.tiles[i] != snap.tiles[i]) throw FormatException('Tiles do not match the seed', i);
    }
    final map = generated;
    if (!map.inBounds(snap.playerPos)) throw FormatException('Player is out of bounds', snap.playerPos);
    for (final m in snap.monsters) {
      if (!map.inBounds(m.pos)) throw FormatException('Monster is out of bounds', m.pos);
    }
    for (final e in snap.explored) {
      if (e > 1) throw FormatException('Explored flag must be 0 or 1', e);
    }
    final player = Player(snap.playerPos)..hp = snap.playerHp;
    final state =
        _SessionState(
            daySeed: snap.daySeed,
            map: map,
            player: player,
            monsterList: snap.monsters,
            rngMonsters: Xorshift32(snap.rngMonstersState),
            rngCombat: Xorshift32(snap.rngCombatState),
            explored: snap.explored,
          )
          ..turn = snap.turn
          ..status = snap.status
          ..floorsCompleted = snap.floorsCompleted
          ..deathCause = snap.causeOfDeath
          ..killedKinds.addAll(snap.killed);
    return GameSession._(state);
  }

  ActionResult apply(GameAction action) {
    if (_state.status != RunStatus.playing) return const Rejected(RejectReason.runOver);
    final List<GameEvent> events;
    switch (action) {
      case Move(:final direction):
        final target = _state.player.pos + direction;
        final victim = _state.monsterList.where((m) => m.pos == target).firstOrNull;
        if (victim != null) {
          events = _playerAttacks(victim);
        } else if (_state.map.isWalkable(target)) {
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
    final all = [...events, if (_state.status == RunStatus.playing) ..._monstersAct()];
    _state.turn += 1;
    _log.add(action);
    return Accepted(all);
  }

  List<GameEvent> _playerAttacks(Monster victim) {
    final roll = Combat.playerAttack(_state.rngCombat);
    victim.hp -= roll.damage;
    final events = <GameEvent>[PlayerAttacked(target: victim.kind, hit: roll.hit, damage: roll.damage)];
    if (victim.hp <= 0) {
      _state.monsterList.remove(victim);
      _state.killedKinds.add(victim.kind);
      events.add(MonsterKilled(victim.kind));
    }
    return events;
  }

  List<GameEvent> _monstersAct() {
    final events = <GameEvent>[];
    final monsters = _state.monsterList;
    for (final m in monsters) {
      final move = MonsterAi.decide(
        m,
        map: _state.map,
        player: _state.player.pos,
        visible: _state.visible,
        monsters: monsters,
      );
      switch (move) {
        case MonsterSteps(:final to):
          m.pos = to;
        case MonsterAttacks():
          final roll = Combat.monsterAttack(_state.rngCombat, m.kind);
          _state.player.hp -= roll.damage;
          events.add(MonsterAttacked(attacker: m.kind, hit: roll.hit, damage: roll.damage));
          if (_state.player.hp <= 0) {
            _state.status = RunStatus.dead;
            _state.deathCause = m.kind;
            events.add(PlayerDied(m.kind));
            return events;
          }
        case MonsterStays():
          break;
      }
    }
    return events;
  }
}

final class _SessionState implements GameState {
  _SessionState({
    required this.daySeed,
    required this.map,
    required this.player,
    required this.monsterList,
    required this.rngMonsters,
    required this.rngCombat,
    Uint8List? explored,
  }) : visible = Uint8List(FloorMap.width * FloorMap.height),
       explored = explored ?? Uint8List(FloorMap.width * FloorMap.height) {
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
  final Xorshift32 rngCombat;
  final List<MonsterKind> killedKinds = [];
  MonsterKind? deathCause;

  @override
  int turn = 0;
  @override
  RunStatus status = RunStatus.playing;
  @override
  int floorsCompleted = 0;

  void updateVision() {
    Fov.compute(map, player.pos, visible);
    // Для восстановленной сессии explored уже содержит visible, поэтому OR ничего не меняет.
    for (var i = 0; i < visible.length; i++) {
      explored[i] |= visible[i];
    }
  }

  @override
  int get floorNumber => 1;
  @override
  MonsterKind? get causeOfDeath => deathCause;
  @override
  Pos get playerPos => player.pos;
  @override
  int get playerHp => player.hp;
  @override
  List<Monster> get monsters => List.unmodifiable(monsterList);
  @override
  List<MonsterKind> get killed => List.unmodifiable(killedKinds);
  @override
  int get score => Scoring.score(this);
}
