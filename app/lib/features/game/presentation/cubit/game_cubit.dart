import 'dart:async';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';
import 'package:talker/talker.dart';

import '../../../../core/network/local_attempts.dart';
import '../../../result/data/models/run_summary.dart';
import 'game_state.dart';

@injectable
class GameCubit extends Cubit<GameUiState> {
  GameCubit(this._talker) : super(const GameUiState.idle());

  static const _logLimit = 50;

  final Talker _talker;
  GameSession? _session;
  DateTime? _dayDate;
  int _revision = 0;
  ActiveAttempt? _attempt;
  bool _saving = false;

  void start(int daySeed, {DateTime? dayDate}) {
    final session = GameSession.start(daySeed);
    _session = session;
    _dayDate = dayDate;
    _attempt = null;
    _revision = 0;
    emit(GameUiState.playing(game: session.state, log: const [], revision: _revision));
  }

  void resume(ActiveAttempt attempt) {
    final restored = attempt.restore();
    _attempt = attempt;
    _session = restored.session;
    _dayDate = attempt.attempt.date;
    _revision = restored.session.state.turn;
    if (_reachedTurnLimit(restored.session.state)) {
      emit(const GameUiState.turnLimitReached());
    } else if (restored.session.state.status == RunStatus.playing) {
      final display = GameSession.deserialize(restored.session.serialize());
      emit(GameUiState.playing(game: display.state, log: restored.events, revision: _revision));
    } else {
      _emitFinished(restored.session);
    }
  }

  void act(GameAction action) {
    final session = _session;
    final current = state;
    if (session == null || current is! GamePlaying || _saving) return;
    final result = session.apply(action);
    _talker.debug('action=${action.code} turn=${session.state.turn}');
    switch (result) {
      case Rejected(reason: RejectReason.runOver):
        return;
      case Rejected(:final reason):
        emit(current.copyWith(rejections: current.rejections + 1, lastRejection: reason));
      case Accepted(:final events):
        final attempt = _attempt;
        if (attempt == null) {
          _publish(session, current, events);
        } else {
          _saving = true;
          unawaited(_save(attempt, session, current, events));
        }
    }
  }

  Future<void> _save(ActiveAttempt attempt, GameSession session, GamePlaying current, List<GameEvent> events) async {
    try {
      await attempt.save(session);
      if (!isClosed) _publish(session, current, events);
    } on AttemptStorageError {
      if (!isClosed) emit(const GameUiState.storageFailed());
    } finally {
      _saving = false;
    }
  }

  void _publish(GameSession session, GamePlaying current, List<GameEvent> events) {
    if (_reachedTurnLimit(session.state)) {
      emit(const GameUiState.turnLimitReached());
      return;
    }
    if (session.state.status != RunStatus.playing) {
      _emitFinished(session);
      return;
    }
    final game = _attempt == null ? session.state : GameSession.deserialize(session.serialize()).state;
    final log = [...current.log, ...events];
    emit(
      GameUiState.playing(
        game: game,
        log: log.length > _logLimit ? log.sublist(log.length - _logLimit) : log,
        revision: ++_revision,
      ),
    );
  }

  bool _reachedTurnLimit(GameState game) =>
      _attempt != null &&
      (game.turn > RunRecord.networkActionLimit ||
          (game.turn == RunRecord.networkActionLimit && game.status == RunStatus.playing));

  void _emitFinished(GameSession session) {
    final game = session.state;
    emit(
      GameUiState.finished(
        RunSummary(
          record: RunRecord(game.daySeed, session.log),
          dayDate: _dayDate,
          attempt: _attempt,
          status: game.status,
          causeOfDeath: game.causeOfDeath,
          depth: game.floorNumber,
          kills: game.killed.length,
          score: game.score,
          stateHash: session.stateHash(),
        ),
      ),
    );
  }
}
