import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_theme.dart';
import '../../../../l10n/l10n.dart';

class Dpad extends StatelessWidget {
  const Dpad({required this.onAction, this.interactionTile, this.onPreview, super.key});

  static const buttonSize = 56.0;
  static const gap = 4.0;

  static const size = Size(3 * buttonSize + 2 * gap, 4 * buttonSize + 3 * gap);

  static bool visibleFor({required double width, required TargetPlatform platform, required bool isWeb}) {
    final phone = !isWeb && (platform == TargetPlatform.android || platform == TargetPlatform.iOS);
    return phone || width < 600;
  }

  final ValueChanged<GameAction> onAction;
  final Tile? interactionTile;
  final ValueChanged<Direction?>? onPreview;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    Widget move(Direction d, String glyph, String label) => _DpadButton(
      glyph: glyph,
      label: label,
      onTap: () => onAction(Move(d)),
      onPressed: () => onPreview?.call(d),
      onCancelled: () => onPreview?.call(null),
    );
    final rows = <List<Widget>>[
      [
        const SizedBox.square(dimension: buttonSize),
        const SizedBox.square(dimension: buttonSize),
        if (interactionTile == Tile.campfire)
          _DpadButton.icon(
            icon: Icons.local_fire_department_outlined,
            label: l10n.dpadFinish,
            onTap: () => onAction(const Finish()),
          )
        else
          _DpadButton(
            glyph: '>',
            label: l10n.dpadDescend,
            onTap: interactionTile == Tile.stairsDown ? () => onAction(const Descend()) : null,
          ),
      ],
      [move(Direction.nw, '↖', l10n.dpadNW), move(Direction.n, '↑', l10n.dpadN), move(Direction.ne, '↗', l10n.dpadNE)],
      [
        move(Direction.w, '←', l10n.dpadW),
        _DpadButton(glyph: '·', label: l10n.dpadWait, onTap: () => onAction(const Wait())),
        move(Direction.e, '→', l10n.dpadE),
      ],
      [move(Direction.sw, '↙', l10n.dpadSW), move(Direction.s, '↓', l10n.dpadS), move(Direction.se, '↘', l10n.dpadSE)],
    ];
    return SizedBox.fromSize(
      size: size,
      child: Column(
        mainAxisAlignment: .spaceBetween,
        children: [for (final row in rows) Row(mainAxisAlignment: .spaceBetween, children: row)],
      ),
    );
  }
}

class _DpadButton extends StatefulWidget {
  const _DpadButton({required this.glyph, required this.label, required this.onTap, this.onPressed, this.onCancelled})
    : icon = null;

  const _DpadButton.icon({required this.icon, required this.label, required this.onTap})
    : glyph = null,
      onPressed = null,
      onCancelled = null;

  final String? glyph;
  final IconData? icon;
  final String label;

  /// null — кнопка неактивна (например, «спуск» не на лестнице).
  final VoidCallback? onTap;
  final VoidCallback? onPressed;
  final VoidCallback? onCancelled;

  @override
  State<_DpadButton> createState() => _DpadButtonState();
}

class _DpadButtonState extends State<_DpadButton> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final fill = switch ((enabled, _pressed)) {
      (false, _) => AppColors.panel.withValues(alpha: .45),
      (true, true) => AppColors.raised,
      (true, false) => AppColors.panel.withValues(alpha: .86),
    };
    final ink = !enabled ? AppColors.muted.withValues(alpha: .42) : AppColors.text;
    final border = !enabled
        ? AppColors.divider.withValues(alpha: .45)
        : (_pressed ? AppColors.accent : AppColors.outline);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      onTap: widget.onTap,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: .opaque,
          excludeFromSemantics: true,
          onTap: widget.onTap,
          onTapDown: enabled
              ? (_) {
                  _setPressed(true);
                  widget.onPressed?.call();
                }
              : null,
          onTapUp: enabled ? (_) => _setPressed(false) : null,
          onTapCancel: enabled
              ? () {
                  _setPressed(false);
                  widget.onCancelled?.call();
                }
              : null,
          child: Container(
            width: Dpad.buttonSize,
            height: Dpad.buttonSize,
            alignment: .center,
            decoration: BoxDecoration(
              color: fill,
              border: Border.all(color: border),
            ),
            child: ExcludeSemantics(
              child: switch (widget.glyph) {
                final glyph? => Text(
                  glyph,
                  style: TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 24, color: ink),
                ),
                null => Icon(widget.icon, size: 24, color: ink),
              },
            ),
          ),
        ),
      ),
    );
  }
}
