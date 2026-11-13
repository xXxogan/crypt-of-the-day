import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../l10n/l10n.dart';
import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';

class GameHud extends StatelessWidget {
  const GameHud({required this.compact, super.key});

  /// Одной строкой (узкий экран) или столбиком (боковая панель).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final style = Theme.of(context).textTheme.bodyMedium;
    return BlocBuilder<GameCubit, GameUiState>(
      builder: (context, state) {
        if (state is! GamePlaying) return const SizedBox.shrink();
        final game = state.game;
        final parts = [
          l10n.hudHp(game.playerHp, Player.maxHp),
          l10n.hudDepth(game.floorNumber),
          l10n.hudKills(game.killed.length),
          l10n.hudTurn(game.turn),
        ];
        return Padding(
          padding: const .symmetric(horizontal: 12, vertical: 8),
          child: compact
              ? Text(parts.join(' · '), style: style, maxLines: 1, overflow: .ellipsis)
              : Column(
                  crossAxisAlignment: .start,
                  children: [for (final p in parts) Text(p, style: style)],
                ),
        );
      },
    );
  }
}
