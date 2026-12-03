import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/theme/app_colors.dart';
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
          GamePlaying(:final log) => log.map((e) => EventText.of(l10n, e)).nonNulls,
          GameIdle() || GameFinished() || GameStorageFailed() || GameTurnLimitReached() => const <String>[],
        };
        final groups = <({String text, int count})>[];
        for (final text in texts) {
          if (groups.isNotEmpty && groups.last.text == text) {
            groups.last = (text: text, count: groups.last.count + 1);
          } else {
            groups.add((text: text, count: 1));
          }
        }
        final visible = groups.length > lines ? groups.sublist(groups.length - lines) : groups;
        final style = Theme.of(context).textTheme.bodyMedium?.copyWith(fontFamily: AppTheme.fontFamily);
        return Padding(
          padding: const .symmetric(horizontal: 12, vertical: 4),
          child: Column(
            crossAxisAlignment: .start,
            children: [for (final (:text, :count) in visible) _line(text, count, style)],
          ),
        );
      },
    );
  }

  Widget _line(String text, int count, TextStyle? style) {
    if (count == 1) return Text(text, maxLines: 1, overflow: .ellipsis, style: style);
    final message = text.endsWith('.') ? text.substring(0, text.length - 1) : text;
    final repeats = '×$count';
    return Semantics(
      label: '$message $repeats',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: .min,
        children: [
          Flexible(
            child: Text(message, maxLines: 1, overflow: .ellipsis, style: style),
          ),
          const SizedBox(width: 6),
          Text(repeats, style: style?.copyWith(color: AppColors.accent)),
        ],
      ),
    );
  }
}
