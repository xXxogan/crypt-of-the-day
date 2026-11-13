import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/theme/app_theme.dart';
import '../../../../l10n/l10n.dart';
import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';
import 'event_text.dart';

class GameLog extends StatelessWidget {
  const GameLog({required this.lines, super.key});

  final int lines;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return BlocBuilder<GameCubit, GameUiState>(
      builder: (context, state) {
        final texts = switch (state) {
          GamePlaying(:final log) => log.map((e) => EventText.of(l10n, e)).nonNulls.toList(),
          GameIdle() => const <String>[],
        };
        final visible = texts.length > lines ? texts.sublist(texts.length - lines) : texts;
        return Padding(
          padding: const .symmetric(horizontal: 12, vertical: 4),
          child: Column(
            crossAxisAlignment: .start,
            children: [
              for (final line in visible)
                Text(
                  line,
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontFamily: AppTheme.fontFamily),
                ),
            ],
          ),
        );
      },
    );
  }
}
