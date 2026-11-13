import 'package:bloc_test/bloc_test.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_cubit.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_state.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  blocTest<GameCubit, GameUiState>(
    'start emits playing at revision 0',
    build: GameCubit.new,
    act: (cubit) => cubit.start(1),
    expect: () => [isA<GamePlaying>().having((s) => s.revision, 'revision', 0).having((s) => s.log, 'log', isEmpty)],
  );

  blocTest<GameCubit, GameUiState>(
    'accepted move bumps revision and logs the event',
    build: GameCubit.new,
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
    build: GameCubit.new,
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
    build: GameCubit.new,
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
    build: GameCubit.new,
    act: (cubit) {
      final run = referenceRuns.firstWhere((r) => r.name == 'hunt_to_death').record;
      cubit.start(run.daySeed);
      run.actions.forEach(cubit.act);
      cubit
        ..act(const Wait())
        ..act(const Descend());
    },
    verify: (cubit) {
      final s = cubit.state as GamePlaying;
      expect(s.game.status, RunStatus.dead);
      expect(s.rejections, 0);
    },
  );

  test('no emission after death', () {
    final cubit = GameCubit();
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
    build: GameCubit.new,
    act: (cubit) => cubit.act(const Wait()),
    expect: () => <GameUiState>[],
  );
}
