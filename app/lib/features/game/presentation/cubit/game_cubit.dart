import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

import 'game_state.dart';

@injectable
class GameCubit extends Cubit<GameUiState> {
  GameCubit() : super(const GameUiState.idle());

  static const _logLimit = 50;

  GameSession? _session;
  int _revision = 0;

  void start(int daySeed) {
    final session = GameSession.start(daySeed);
    _session = session;
    _revision = 0;
    emit(GameUiState.playing(game: session.state, log: const [], revision: _revision));
  }

  void act(GameAction action) {
    final session = _session;
    final current = state;
    if (session == null || current is! GamePlaying) return;
    switch (session.apply(action)) {
      case Rejected(reason: RejectReason.runOver):
        return;
      case Rejected(:final reason):
        emit(current.copyWith(rejections: current.rejections + 1, lastRejection: reason));
      case Accepted(:final events):
        final log = [...current.log, ...events];
        emit(
          GameUiState.playing(
            game: session.state,
            log: log.length > _logLimit ? log.sublist(log.length - _logLimit) : log,
            revision: ++_revision,
          ),
        );
    }
  }
}
