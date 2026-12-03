import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../flame/camera_math.dart';
import '../flame/field_metrics.dart';
import 'dpad.dart';
import 'game_hud.dart';
import 'game_log.dart';

/// Раскладка экрана игры. Три режима:
/// узкий — HUD и журнал строками над и под полем, D-pad поверх поля;
/// широкий с D-pad (телефон в альбоме) — поле на весь экран, HUD, журнал и D-pad поверх него;
/// широкий без D-pad — поле и боковая панель.
class GameLayout extends StatelessWidget {
  const GameLayout({required this.field, this.dpad, super.key});

  final Widget Function(double scale, FieldOverlay overlay) field;
  final Widget? dpad;

  static const _dpadInset = 12.0;
  static const _overlayTop = 40.0;
  static const _overlayBottom = 56.0;
  static const _edge = BorderSide(color: AppColors.divider);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final narrow = FieldMetrics.isNarrow(width);
        final dpad = this.dpad;
        if (narrow) {
          final scale = FieldMetrics.scale(width, narrow: true);
          final overlay = (dpad: dpad == null ? Size.zero : Dpad.size, top: 0.0, bottom: 0.0, focusOnCenter: false);
          return Column(
            crossAxisAlignment: .stretch,
            children: [
              const _Band(
                border: Border(bottom: _edge),
                child: GameHud(compact: true),
              ),
              Expanded(child: _withDpad(field(scale, overlay), dpad)),
              _Band(
                border: const Border(top: _edge),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: _compactLogHeight(context)),
                  child: const GameLog(lines: 2),
                ),
              ),
            ],
          );
        }
        if (dpad != null) {
          final scale = FieldMetrics.scale(width, narrow: false);
          final overlay = (
            dpad: Dpad.size,
            top: math.max(_overlayTop, GameHud.compactHeight(context)),
            bottom: math.max(_overlayBottom, _compactLogHeight(context)),
            focusOnCenter: true,
          );
          return Stack(
            children: [
              Positioned.fill(child: field(scale, overlay)),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _Band(
                  border: Border(bottom: _edge),
                  translucent: true,
                  child: GameHud(compact: true),
                ),
              ),
              Positioned(
                left: 0,
                bottom: 0,
                right: Dpad.size.width + 2 * _dpadInset,
                child: const _Band(
                  border: Border(top: _edge),
                  translucent: true,
                  child: GameLog(lines: 2),
                ),
              ),
              Positioned(right: _dpadInset, bottom: _dpadInset, child: dpad),
            ],
          );
        }
        final scale = FieldMetrics.scale(FieldMetrics.fieldWidth(width), narrow: false);
        return Row(
          crossAxisAlignment: .stretch,
          children: [
            Expanded(child: field(scale, CameraMath.noOverlay)),
            const SizedBox(
              key: ValueKey('game-side-panel'),
              width: FieldMetrics.sidePanelWidth,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(left: _edge),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AppColors.panel, AppColors.background],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    GameHud(compact: false),
                    Divider(height: 1, thickness: 1, indent: 20, endIndent: 20, color: AppColors.divider),
                    Padding(padding: EdgeInsets.fromLTRB(8, 8, 8, 0), child: GameLog(lines: 6)),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static double _compactLogHeight(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final fontSize = MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14);
    return (8 + 2 * fontSize * (style?.height ?? 1.5)).ceilToDouble();
  }

  Widget _withDpad(Widget field, Widget? dpad) => dpad == null
      ? field
      : Stack(
          children: [
            Positioned.fill(child: field),
            Positioned(right: _dpadInset, bottom: _dpadInset, child: dpad),
          ],
        );
}

class _Band extends StatelessWidget {
  const _Band({required this.border, required this.child, this.translucent = false});

  final Border border;
  final Widget child;
  final bool translucent;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: translucent ? AppColors.panel.withValues(alpha: .89) : AppColors.panel,
      border: border,
    ),
    child: child,
  );
}
