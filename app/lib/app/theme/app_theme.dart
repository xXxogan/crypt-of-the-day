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
    return ThemeData(colorScheme: scheme, scaffoldBackgroundColor: AppColors.background, fontFamily: fontFamily);
  }
}
