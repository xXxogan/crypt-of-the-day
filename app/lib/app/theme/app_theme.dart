import 'package:flutter/material.dart';

import 'app_colors.dart';

abstract final class AppTheme {
  static const fontFamily = 'JetBrainsMono';

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.accent, brightness: .dark).copyWith(
      primary: AppColors.accent,
      onPrimary: AppColors.background,
      surface: AppColors.background,
      onSurface: AppColors.text,
      onSurfaceVariant: AppColors.muted,
      surfaceContainer: AppColors.panel,
      surfaceContainerHigh: AppColors.raised,
      outline: AppColors.outline,
      outlineVariant: AppColors.divider,
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.background,
      fontFamily: fontFamily,
      filledButtonTheme: FilledButtonThemeData(
        style:
            FilledButton.styleFrom(
              minimumSize: const Size(72, 48),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              textStyle: const TextStyle(fontFamily: fontFamily, fontWeight: FontWeight.w700),
              shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(4))),
            ).copyWith(
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? const BorderSide(color: AppColors.background, width: 2)
                    : null,
              ),
            ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: AppColors.panel,
        contentTextStyle: TextStyle(fontFamily: fontFamily, color: AppColors.accent, fontSize: 14),
        behavior: .floating,
        elevation: 0,
        shape: RoundedRectangleBorder(side: BorderSide(color: AppColors.outline)),
      ),
    );
  }
}
