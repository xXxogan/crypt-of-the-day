import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../l10n/l10n.dart';
import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';

class GameHud extends StatelessWidget {
  const GameHud({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocBuilder<GameCubit, GameUiState>(
      builder: (context, state) => switch (state) {
        GamePlaying(:final game) => Padding(
          padding: const .symmetric(horizontal: 12, vertical: 8),
          child: Text(
            '${l10n.hudHp(game.playerHp, Player.maxHp)} · ${l10n.hudTurn(game.turn)}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        GameIdle() => const SizedBox.shrink(),
      },
    );
  }
}
