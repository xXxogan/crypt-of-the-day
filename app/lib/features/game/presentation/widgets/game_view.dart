import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';
import '../flame/crypt_game.dart';
import '../../../../l10n/l10n.dart';
import 'game_hud.dart';
import 'game_log.dart';

class GameView extends StatefulWidget {
  const GameView({super.key});

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> {
  late final CryptGame _game = CryptGame(onAction: context.read<GameCubit>().act);

  @override
  void initState() {
    super.initState();
    _show(context.read<GameCubit>().state);
  }

  void _show(GameUiState state) {
    if (state case GamePlaying(:final game, :final revision)) _game.show(game, revision);
  }

  @override
  Widget build(BuildContext context) {
    _game.devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    return MultiBlocListener(
      listeners: [
        BlocListener<GameCubit, GameUiState>(listener: (_, state) => _show(state)),
        BlocListener<GameCubit, GameUiState>(
          listenWhen: (prev, curr) => prev is GamePlaying && curr is GamePlaying && curr.rejections > prev.rejections,
          listener: (context, _) => ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.l10n.toastNotOnStairs), duration: const Duration(milliseconds: 1500)),
          ),
        ),
      ],
      child: SafeArea(
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            const GameHud(),
            Expanded(child: GameWidget(game: _game)),
            const GameLog(lines: 3),
          ],
        ),
      ),
    );
  }
}
