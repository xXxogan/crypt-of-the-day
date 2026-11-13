import 'package:flutter/material.dart';

import 'app_colors.dart';

abstract final class AppTheme {
  static const fontFamily = 'JetBrainsMono';

  static ThemeData dark() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: AppColors.accent,
          brightness: .dark,
          dynamicSchemeVariant: .monochrome,
        ).copyWith(
          primary: AppColors.accent,
          onPrimary: AppColors.background,
          surface: AppColors.background,
          onSurface: AppColors.text,
        );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.background,
      fontFamily: fontFamily,
      // Стандартная светлая плашка Material выбивается из терминального вида.
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: AppColors.background,
        contentTextStyle: TextStyle(fontFamily: fontFamily, color: AppColors.accent, fontSize: 14),
        behavior: .floating,
        elevation: 0,
        shape: RoundedRectangleBorder(side: BorderSide(color: AppColors.accent)),
      ),
    );
  }
}
