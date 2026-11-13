import 'package:flutter/services.dart';

import 'app_theme.dart';

abstract final class AppFonts {
  /// На web шрифт из ассетов догружается асинхронно: до этого TextPainter меряет клетку
  /// запасным шрифтом, и сетка поля «прыгает». Грузим явно до первого кадра.
  static Future<void> ensureLoaded() =>
      (FontLoader(AppTheme.fontFamily)
            ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Regular.ttf'))
            ..addFont(rootBundle.load('assets/fonts/JetBrainsMono-Bold.ttf')))
          .load();
}
