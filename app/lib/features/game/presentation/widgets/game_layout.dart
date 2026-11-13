import 'package:flutter/material.dart';

import '../flame/field_metrics.dart';
import 'game_hud.dart';
import 'game_log.dart';

/// Раскладка экрана игры; [field] получает размер шрифта, посчитанный от ширины поля.
class GameLayout extends StatelessWidget {
  const GameLayout({required this.field, super.key});

  final Widget Function(double fontSize) field;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final narrow = FieldMetrics.isNarrow(width);
        final fontSize = FieldMetrics.fontSize(FieldMetrics.fieldWidth(width), narrow: narrow);
        if (narrow) {
          return Column(
            crossAxisAlignment: .stretch,
            children: [
              const GameHud(compact: true),
              Expanded(child: field(fontSize)),
              const GameLog(lines: 2),
            ],
          );
        }
        return Row(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(child: field(fontSize)),
            const SizedBox(
              key: ValueKey('game-side-panel'),
              width: FieldMetrics.sidePanelWidth,
              child: Column(
                crossAxisAlignment: .stretch,
                children: [GameHud(compact: false), Spacer(), GameLog(lines: 6)],
              ),
            ),
          ],
        );
      },
    );
  }
}
