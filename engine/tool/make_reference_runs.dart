// Генерирует lib/reference_runs.dart: три эталонных забега и их хэши, снятые на VM.
// Запуск из engine/: dart run tool/make_reference_runs.dart [--write]
// Перегенерировать нужно только при намеренном изменении правил или формата — это меняет эталон.
import 'dart:io';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/core/xorshift32.dart';

const _w = FloorMap.width;

void main(List<String> args) {
  final runs = [
    // Seed подобраны так, чтобы покрыть все исходы: долгий забег с убийствами, смерть, спуск.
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
    final session = GameSession.start(spec.seed);
    spec.play(session, Xorshift32(spec.seed ^ 0x5EED5EED));
    final record = RunRecord(spec.seed, session.log);
    final replayed = GameSession.replay(spec.seed, session.log);
    if (replayed.stateHash() != session.stateHash()) throw StateError('${spec.name}: replay hash differs');
    stdout.writeln(
      '${spec.name}: actions=${session.log.length} status=${session.state.status.name} '
      'kills=${session.state.killed.length} hash=${session.stateHash().toRadixString(16)}',
    );
    out
      ..writeln('  ReferenceRun(')
      ..writeln("    name: '${spec.name}',")
      ..writeln('    expectedStatus: RunStatus.${session.state.status.name},')
      ..writeln('    expectedHash: 0x${session.stateHash().toRadixString(16).padLeft(8, '0').toUpperCase()},')
      ..writeln('    encoded:');
    final encoded = record.encode();
    for (var i = 0; i < encoded.length; i += 100) {
      final end = i + 100 < encoded.length ? i + 100 : encoded.length;
      out.writeln("        '${encoded.substring(i, end)}'");
    }
    out
      ..writeln('        ,')
      ..writeln('  ),');
  }
  out.writeln('];');
  if (args.contains('--write')) {
    File('lib/reference_runs.dart').writeAsStringSync(out.toString());
    stdout.writeln('written lib/reference_runs.dart');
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

/// Бродит, затем идёт к лестнице и спускается.
void _escape(GameSession s, Xorshift32 rng) {
  for (var i = 0; i < 150 && s.state.status == RunStatus.playing; i++) {
    s.apply(GameAction.decode(rng.nextInt(9)));
  }
  while (s.state.status == RunStatus.playing) {
    final st = s.state;
    if (st.playerPos == st.map.stairs) {
      s.apply(const Descend());
    } else {
      s.apply(Move(_stepToward(st, st.map.stairs)));
    }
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
