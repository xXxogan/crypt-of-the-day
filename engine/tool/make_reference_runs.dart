// Генерирует lib/reference_runs.dart: эталонные забеги и их хэши, снятые на VM.
// Запуск из engine/: dart run tool/make_reference_runs.dart [--write]
// Перегенерировать нужно только при намеренном изменении правил или формата — это меняет эталон.
import 'dart:io';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/core/xorshift32.dart';

const _w = FloorMap.width;

void main(List<String> args) {
  final runs = [
    // Seed подобраны так, чтобы покрыть все исходы: долгий забег, смерть и выход у костра.
    _Spec('long_wander', 26, _wander(target: 1200)),
    _Spec('hunt_to_death', 9, _hunt),
    _Spec('escape', 2, _escape),
  ];
  final out = StringBuffer()
    ..writeln('// Сгенерировано tool/make_reference_runs.dart — руками не править.')
    ..writeln('// Хэши сняты на Dart VM; тест детерминизма сверяет их на VM, dart2js и dart2wasm.')
    ..writeln("import 'src/rules/reference_run.dart';")
    ..writeln("import 'src/rules/run_status.dart';")
    ..writeln()
    ..writeln("export 'src/rules/reference_run.dart';")
    ..writeln()
    ..writeln('const referenceRuns = <ReferenceRun>[');
  for (final spec in runs) {
    out.writeln('  ReferenceRun(');
    _writeReference(out, spec, indent: '  ');
    out.writeln('  ),');
  }
  out
    ..writeln('];')
    ..writeln()
    ..writeln('const twoFloorReference = ReferenceRun(');
  _writeReference(out, _Spec('two_floor_campfire', 0, _escapeAcrossFloors), indent: '');
  out.writeln(');');
  if (args.contains('--write')) {
    File('lib/reference_runs.dart').writeAsStringSync(out.toString());
    stdout.writeln('written lib/reference_runs.dart');
  }
}

void _writeReference(StringBuffer out, _Spec spec, {required String indent}) {
  final session = GameSession.start(spec.seed);
  spec.play(session, Xorshift32(spec.seed ^ 0x5EED5EED));
  final record = RunRecord(spec.seed, session.log);
  final replayed = GameSession.replay(spec.seed, session.log);
  if (replayed.stateHash() != session.stateHash()) throw StateError('${spec.name}: replay hash differs');
  final hash = session.stateHash().toRadixString(16).padLeft(8, '0').toUpperCase();
  stdout.writeln(
    '${spec.name}: actions=${session.log.length} status=${session.state.status.name} '
    'kills=${session.state.killed.length} hash=$hash',
  );
  out
    ..writeln("$indent  name: '${spec.name}',")
    ..writeln('$indent  expectedStatus: RunStatus.${session.state.status.name},')
    ..writeln('$indent  expectedHash: 0x$hash,')
    ..writeln('$indent  encoded:');
  final encoded = record.encode();
  for (var i = 0; i < encoded.length; i += 100) {
    final end = i + 100 < encoded.length ? i + 100 : encoded.length;
    final suffix = end == encoded.length ? ',' : '';
    out.writeln("$indent      '${encoded.substring(i, end)}'$suffix");
  }
}

final class _Spec {
  _Spec(this.name, this.seed, this.play);
  final String name;
  final int seed;
  final void Function(GameSession, Xorshift32) play;
}

void Function(GameSession, Xorshift32) _wander({required int target}) => (s, rng) {
  while (s.state.status == RunStatus.playing && s.log.length < target) {
    final code = rng.nextInt(9);
    s.apply(GameAction.decode(code));
  }
};

/// Идёт к ближайшему живому монстру и бьёт, пока не погибнет или не перебьёт всех.
void _hunt(GameSession s, Xorshift32 rng) {
  while (s.state.status == RunStatus.playing && s.log.length < 3000) {
    final st = s.state;
    if (st.monsters.isEmpty) {
      s.apply(GameAction.decode(rng.nextInt(9)));
      continue;
    }
    final target = st.monsters.reduce((a, b) => a.pos.chebyshev(st.playerPos) <= b.pos.chebyshev(st.playerPos) ? a : b);
    s.apply(Move(_stepToward(st, target.pos)));
  }
}

/// Бродит, затем идёт к выходу с обоих этажей.
void _escape(GameSession s, Xorshift32 rng) {
  for (var i = 0; i < 150 && s.state.status == RunStatus.playing; i++) {
    s.apply(GameAction.decode(rng.nextInt(9)));
  }
  _escapeAcrossFloors(s, rng);
}

void _escapeAcrossFloors(GameSession session, Xorshift32 _) {
  while (session.state.status == RunStatus.playing && session.state.turn < 800) {
    final state = session.state;
    final goal = state.map.goal;
    if (state.playerPos == goal) {
      final action = state.map.at(goal) == Tile.campfire ? const Finish() : const Descend();
      if (session.apply(action) is Rejected) throw StateError('Rejected action on the goal tile');
    } else {
      session.apply(Move(_stepToward(state, goal)));
    }
  }
  if (session.state.status != RunStatus.escaped) {
    throw StateError('The two-floor fixture must reach the campfire');
  }
}

Direction _stepToward(GameState st, Pos goal) {
  final dist = Bfs.distances(st.map, goal);
  final here = dist[st.playerPos.y * _w + st.playerPos.x];
  return Direction.values.firstWhere((d) {
    final n = st.playerPos + d;
    return st.map.isWalkable(n) && dist[n.y * _w + n.x] == here - 1;
  });
}
