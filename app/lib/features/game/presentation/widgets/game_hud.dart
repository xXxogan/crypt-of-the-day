import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../l10n/l10n.dart';
import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';

class GameHud extends StatelessWidget {
  const GameHud({required this.compact, super.key});

  static const _compactFontSize = 12.0;
  static const _compactLineHeight = 1.25;
  static const _compactInset = 8.0;
  static const _meterGap = 4.0;
  static const _compactMeterHeight = 4.0;

  /// Строкой с переносами (узкий экран) или столбиком (боковая панель).
  final bool compact;

  static double compactHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_compactFontSize) * _compactLineHeight +
      2 * _compactInset +
      _meterGap +
      _compactMeterHeight;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final style = compact
        ? textTheme.bodyMedium?.copyWith(fontSize: _compactFontSize, height: _compactLineHeight, letterSpacing: 0)
        : textTheme.bodyMedium;
    return BlocBuilder<GameCubit, GameUiState>(
      builder: (context, state) {
        if (state is! GamePlaying) return const SizedBox.shrink();
        final game = state.game;
        final stats = [l10n.hudDepth(game.floorNumber), l10n.hudKills(game.killed.length), l10n.hudTurn(game.turn)];
        final health = _health(
          l10n.hudHp(game.playerHp, Player.maxHp),
          (game.playerHp / Player.maxHp).clamp(0.0, 1.0),
          compact ? style : textTheme.titleMedium,
        );
        final statsStyle = style?.copyWith(color: AppColors.muted);
        return Padding(
          padding: compact
              ? const EdgeInsets.symmetric(horizontal: 12, vertical: _compactInset)
              : const EdgeInsets.all(20),
          child: compact
              ? Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  crossAxisAlignment: .center,
                  children: [
                    health,
                    for (final stat in stats) Text(stat, style: statsStyle),
                  ],
                )
              : Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    health,
                    const SizedBox(height: 16),
                    for (final stat in stats)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(stat, style: statsStyle),
                      ),
                    if (game.map.at(game.playerPos) == Tile.campfire)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(l10n.finishKeyboardHint, style: style?.copyWith(color: AppColors.accent)),
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }

  Widget _health(String label, double fraction, TextStyle? style) {
    final height = compact ? _compactMeterHeight : 6.0;
    return Semantics(
      container: true,
      label: label,
      excludeSemantics: true,
      child: Stack(
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: height + _meterGap),
            child: Text(
              label,
              style: style?.copyWith(color: AppColors.text, fontWeight: FontWeight.w700),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: height,
              color: AppColors.health,
              backgroundColor: AppColors.healthTrack,
              borderRadius: const BorderRadius.all(Radius.circular(2)),
              stopIndicatorColor: Colors.transparent,
              trackGap: 0,
            ),
          ),
        ],
      ),
    );
  }
}
