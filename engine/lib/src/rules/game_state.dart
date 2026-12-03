import 'dart:typed_data';

import '../entities/monster.dart';
import '../entities/monster_kind.dart';
import '../geo/pos.dart';
import '../map/floor_map.dart';
import 'run_status.dart';

/// Только для чтения: сессия меняет состояние на месте, клиент читает его после хода.
abstract interface class GameState {
  int get daySeed;

  /// 1-based.
  int get floorNumber;
  int get turn;
  RunStatus get status;

  /// Не null только при [RunStatus.dead].
  MonsterKind? get causeOfDeath;
  FloorMap get map;
  Pos get playerPos;
  int get playerHp;
  Pos? get vial;

  /// Живые, по возрастанию id.
  List<Monster> get monsters;

  /// 1 — клетка видна сейчас; индекс `y * FloorMap.width + x`.
  Uint8List get visible;

  /// 1 — клетку видели хоть раз.
  Uint8List get explored;

  /// В порядке убийств.
  List<MonsterKind> get killed;
  int get floorsCompleted;
  int get score;
}
