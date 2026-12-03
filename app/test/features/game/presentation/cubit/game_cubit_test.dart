import 'package:bloc_test/bloc_test.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/app/di/injection.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/local_attempts.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_cubit.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talker/talker.dart';

GameCubit _quietCubit() => GameCubit(Talker(settings: TalkerSettings(enabled: false)));

void main() {
  test('network turn becomes visible after a durable commit and resumes from a new cubit', () async {
    final storage = MemoryAttemptStorage();
    final local = LocalAttempts('server', storage: storage);
    final date = DateTime.utc(2026, 11, 25);
    final remote = DailyAttempt('attempt', date, 0);
    final active = await local.open('owner', remote, startKey: await local.intent('owner', date));
    final cubit = _quietCubit()..resume(active);
    addTearDown(cubit.close);
    final next = cubit.stream.first;

    cubit.act(const Wait());

    expect((cubit.state as GamePlaying).game.turn, 0);
    expect((await next as GamePlaying).game.turn, 1);
    final resumed = _quietCubit()..resume(await local.open('owner', remote));
    addTearDown(resumed.close);
    expect((resumed.state as GamePlaying).game.turn, 1);
  });

  test('logs the action code and resulting turn at debug level', () async {
    configureDependencies();
    addTearDown(() => getIt.reset());
    await getIt.unregister<Talker>();
    final talker = Talker(settings: TalkerSettings(useConsoleLogs: false));
    getIt.registerSingleton(talker);
    final cubit = getIt<GameCubit>()..start(1);
    addTearDown(cubit.close);

    cubit
      ..act(const Descend())
      ..act(const Wait());

    expect(talker.history.map((entry) => (entry.logLevel, entry.message)), [
      (LogLevel.debug, 'action=9 turn=0'),
      (LogLevel.debug, 'action=8 turn=1'),
    ]);
  });

  final death = referenceRuns.singleWhere((run) => run.expectedStatus == RunStatus.dead);
  for (final (reference, depth, kills, score, hash) in [
    (twoFloorReference, 2, 1, 205, 0xDAB6FA8F),
    (death, 1, 5, 40, 0xFDCF851D),
  ]) {
    test('${reference.name} reports the final two-floor run summary', () {
      final cubit = _quietCubit();
      addTearDown(cubit.close);
      final record = reference.record;
      cubit.start(record.daySeed);
      cubit.act(const Descend()); // Rejected at the entrance.
      record.actions.take(record.actions.length - 1).forEach(cubit.act);
      expect(cubit.state, isA<GamePlaying>());

      cubit.act(record.actions.last);

      expect(cubit.state, isA<GameFinished>());
      final summary = (cubit.state as GameFinished).summary;
      final died = reference.expectedStatus == RunStatus.dead;
      expect(summary.status, reference.expectedStatus);
      expect(summary.causeOfDeath, died ? MonsterKind.goblin : isNull);
      expect(summary.depth, depth);
      expect(summary.kills, kills);
      expect(summary.score, score);
      expect(summary.stateHash, hash);
      expect(summary.record.daySeed, record.daySeed);
      expect(summary.record.actions, record.actions);
      final stored = RunRecord.decode(summary.record.encode());
      expect(GameSession.replay(stored.daySeed, stored.actions).stateHash(), hash);
    });
  }

  blocTest<GameCubit, GameUiState>(
    'start emits playing at revision 0',
    build: _quietCubit,
    act: (cubit) => cubit.start(1),
    expect: () => [isA<GamePlaying>().having((s) => s.revision, 'revision', 0).having((s) => s.log, 'log', isEmpty)],
  );

  blocTest<GameCubit, GameUiState>(
    'accepted move bumps revision and logs the event',
    build: _quietCubit,
    act: (cubit) => cubit
      ..start(1)
      ..act(const Move(Direction.e)),
    skip: 1,
    expect: () => [
      isA<GamePlaying>()
          .having((s) => s.revision, 'revision', 1)
          .having((s) => s.log.single, 'event', isA<PlayerMoved>())
          .having((s) => s.game.turn, 'turn', 1),
    ],
  );

  blocTest<GameCubit, GameUiState>(
    'descend off the stairs signals a rejection without touching revision or log',
    build: _quietCubit,
    act: (cubit) => cubit
      ..start(1)
      ..act(const Descend()),
    skip: 1,
    expect: () => [
      isA<GamePlaying>()
          .having((s) => s.rejections, 'rejections', 1)
          .having((s) => s.lastRejection, 'lastRejection', RejectReason.notOnStairs)
          .having((s) => s.revision, 'revision', 0)
          .having((s) => s.log, 'log', isEmpty),
    ],
  );

  blocTest<GameCubit, GameUiState>(
    'two rejections in a row count twice',
    build: _quietCubit,
    act: (cubit) => cubit
      ..start(1)
      ..act(const Descend())
      ..act(const Descend()),
    skip: 1,
    expect: () => [
      isA<GamePlaying>().having((s) => s.rejections, 'rejections', 1),
      isA<GamePlaying>().having((s) => s.rejections, 'rejections', 2),
    ],
  );

  blocTest<GameCubit, GameUiState>(
    'actions after death are rejected silently',
    build: _quietCubit,
    act: (cubit) {
      final run = referenceRuns.firstWhere((r) => r.name == 'hunt_to_death').record;
      cubit.start(run.daySeed);
      run.actions.forEach(cubit.act);
      cubit
        ..act(const Wait())
        ..act(const Descend());
    },
    verify: (cubit) {
      expect((cubit.state as GameFinished).summary.status, RunStatus.dead);
    },
  );

  test('no emission after death', () {
    final cubit = _quietCubit();
    final run = referenceRuns.firstWhere((r) => r.name == 'hunt_to_death').record;
    cubit.start(run.daySeed);
    run.actions.forEach(cubit.act);
    final before = cubit.state;
    cubit
      ..act(const Wait())
      ..act(const Descend());
    expect(identical(cubit.state, before), isTrue);
    addTearDown(cubit.close);
  });

  blocTest<GameCubit, GameUiState>(
    'act before start is ignored',
    build: _quietCubit,
    act: (cubit) => cubit.act(const Wait()),
    expect: () => <GameUiState>[],
  );
}
