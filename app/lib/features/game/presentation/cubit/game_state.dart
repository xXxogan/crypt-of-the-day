import 'package:crypt_engine/crypt_engine.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'game_state.freezed.dart';

@freezed
sealed class GameUiState with _$GameUiState {
  const factory GameUiState.idle() = GameIdle;

  /// [game] мутирует внутри сессии; новое [revision] — сигнал перерисовать.
  const factory GameUiState.playing({required GameState game, required List<GameEvent> log, required int revision}) =
      GamePlaying;
}
