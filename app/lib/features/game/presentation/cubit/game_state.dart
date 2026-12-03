import 'package:crypt_engine/crypt_engine.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../../../result/data/models/run_summary.dart';

part 'game_state.freezed.dart';

@freezed
sealed class GameUiState with _$GameUiState {
  const factory GameUiState.idle() = GameIdle;

  /// [game] мутирует внутри сессии; новое [revision] — сигнал перерисовать.
  ///
  /// [rejections] растёт на каждое отклонение действия (сигнал для тоста), [revision] при этом не меняется.
  const factory GameUiState.playing({
    required GameState game,
    required List<GameEvent> log,
    required int revision,
    @Default(0) int rejections,
    RejectReason? lastRejection,
  }) = GamePlaying;

  const factory GameUiState.finished(RunSummary summary) = GameFinished;

  const factory GameUiState.storageFailed() = GameStorageFailed;

  const factory GameUiState.turnLimitReached() = GameTurnLimitReached;
}
