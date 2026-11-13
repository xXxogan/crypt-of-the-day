import 'package:crypt_engine/crypt_engine.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';
import '../flame/crypt_game.dart';
import '../input/swipe_interpreter.dart';
import '../../../../l10n/l10n.dart';
import 'game_layout.dart';

class GameView extends StatefulWidget {
  const GameView({super.key});

  @override
  State<GameView> createState() => _GameViewState();
}

class _GameViewState extends State<GameView> {
  Offset _swipe = Offset.zero;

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
        child: GameLayout(
          field: (fontSize) {
            _game.fontSize = fontSize;
            // Направление — по сумме смещений за весь жест и один раз, при отпускании.
            return GestureDetector(
              behavior: .opaque,
              onPanStart: (_) => _swipe = Offset.zero,
              onPanUpdate: (details) => _swipe += details.delta,
              onPanEnd: (_) {
                final direction = SwipeInterpreter.directionOf(_swipe);
                if (direction != null) context.read<GameCubit>().act(Move(direction));
              },
              child: GameWidget(game: _game),
            );
          },
        ),
      ),
    );
  }
}
