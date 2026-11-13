import 'package:bloc_test/bloc_test.dart';
import 'package:crypt_engine/crypt_engine.dart';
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
    'rejected action emits nothing',
    build: GameCubit.new,
    act: (cubit) => cubit
      ..start(1)
      ..act(const Descend()),
    skip: 1,
    expect: () => <GameUiState>[],
  );

  blocTest<GameCubit, GameUiState>(
    'act before start is ignored',
    build: GameCubit.new,
    act: (cubit) => cubit.act(const Wait()),
    expect: () => <GameUiState>[],
  );
}
