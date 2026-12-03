import 'dart:typed_data';

import '../core/u32.dart';
import '../entities/monster.dart';
import '../entities/monster_kind.dart';
import '../geo/pos.dart';
import '../map/floor_map.dart';
import 'run_record.dart';
import 'run_status.dart';

final class SessionSnapshot {
  SessionSnapshot({
    required this.daySeed,
    required this.floorNumber,
    required this.turn,
    required this.status,
    required this.causeOfDeath,
    required this.playerPos,
    required this.playerHp,
    required this.floorsCompleted,
    required this.rngMonstersState,
    required this.rngCombatState,
    required this.killed,
    required this.monsters,
    required this.tiles,
    required this.explored,
    this.vial,
  });

  final int daySeed, floorNumber, turn, playerHp, floorsCompleted, rngMonstersState, rngCombatState;
  final RunStatus status;
  final MonsterKind? causeOfDeath;
  final Pos playerPos;
  final Pos? vial;
  final List<MonsterKind> killed;
  final List<Monster> monsters;
  final Uint8List tiles, explored;
}

/// Все числа снимка — u32 little-endian.
abstract final class StateCodec {
  static Uint8List encode(SessionSnapshot s) {
    final cells = FloorMap.width * FloorMap.height;
    final words = 15 + s.killed.length + s.monsters.length * 5;
    final bytes = Uint8List(words * 4 + 2 * cells);
    final d = ByteData.sublistView(bytes);
    var at = 0;
    // Отрицательный hp пишем дополнением до 2^32: так одинаково на VM и в вебе.
    void put(int v) {
      d.setUint32(at, v & U32.mask, Endian.little);
      at += 4;
    }

    put(RunRecord.formatVersion);
    put(s.daySeed);
    put(s.floorNumber);
    put(s.turn);
    put(s.status.index);
    put(s.causeOfDeath == null ? 0 : s.causeOfDeath!.index + 1);
    put(s.playerPos.x);
    put(s.playerPos.y);
    put(s.playerHp);
    put(s.floorsCompleted);
    put(s.rngMonstersState);
    put(s.rngCombatState);
    final vial = s.vial;
    put(vial == null ? 0 : vial.y * FloorMap.width + vial.x + 1);
    put(s.killed.length);
    for (final k in s.killed) {
      put(k.index);
    }
    put(s.monsters.length);
    for (final m in s.monsters) {
      put(m.id);
      put(m.kind.index);
      put(m.pos.x);
      put(m.pos.y);
      put(m.hp);
    }
    bytes.setRange(at, at + cells, s.tiles);
    bytes.setRange(at + cells, at + 2 * cells, s.explored);
    return bytes;
  }

  static SessionSnapshot decode(Uint8List bytes) {
    final cells = FloorMap.width * FloorMap.height;
    final d = ByteData.sublistView(bytes);
    var at = 0;
    int next() {
      if (at + 4 > bytes.length) throw FormatException('Unexpected end of data', bytes, at);
      final v = d.getUint32(at, Endian.little);
      at += 4;
      return v;
    }

    int nextSigned() => next().toSigned(32);

    T enumAt<T>(List<T> values, int index, String what) {
      if (index < 0 || index >= values.length) throw FormatException('Unknown $what index', index);
      return values[index];
    }

    final v = next();
    if (v != RunRecord.formatVersion) throw FormatException('Unsupported version', v);
    final daySeed = next();
    final floorNumber = next();
    final turn = next();
    final status = enumAt(RunStatus.values, next(), 'status');
    final cause = next();
    final causeOfDeath = cause == 0 ? null : enumAt(MonsterKind.values, cause - 1, 'monster kind');
    final playerPos = Pos(next(), next());
    final playerHp = nextSigned();
    final floorsCompleted = next();
    final rngMonsters = next();
    final rngCombat = next();
    final vialCode = next();
    if (vialCode > cells || (floorNumber != 1 && vialCode != 0)) {
      throw FormatException('Invalid vial position', vialCode);
    }
    final vialIndex = vialCode - 1;
    final vial = vialCode == 0 ? null : Pos(vialIndex % FloorMap.width, vialIndex ~/ FloorMap.width);
    // Длины проверяем до выделения списков, чтобы битое число не раздуло память.
    final killedCount = next();
    if (killedCount * 4 > bytes.length - at) throw FormatException('Killed count exceeds data', killedCount);
    final killed = [for (var i = 0; i < killedCount; i++) enumAt(MonsterKind.values, next(), 'monster kind')];
    final monsterCount = next();
    if (monsterCount * 20 > bytes.length - at) throw FormatException('Monster count exceeds data', monsterCount);
    final monsters = <Monster>[];
    for (var i = 0; i < monsterCount; i++) {
      final id = next();
      final kind = enumAt(MonsterKind.values, next(), 'monster kind');
      final pos = Pos(next(), next());
      monsters.add(Monster(id: id, kind: kind, pos: pos, hp: nextSigned()));
    }
    if (bytes.length - at != 2 * cells) throw FormatException('Bad length of map sections', bytes.length);
    return SessionSnapshot(
      daySeed: daySeed,
      floorNumber: floorNumber,
      turn: turn,
      status: status,
      causeOfDeath: causeOfDeath,
      playerPos: playerPos,
      playerHp: playerHp,
      floorsCompleted: floorsCompleted,
      rngMonstersState: rngMonsters,
      rngCombatState: rngCombat,
      killed: killed,
      monsters: monsters,
      tiles: Uint8List.fromList(bytes.sublist(at, at + cells)),
      explored: Uint8List.fromList(bytes.sublist(at + cells)),
      vial: vial,
    );
  }
}
