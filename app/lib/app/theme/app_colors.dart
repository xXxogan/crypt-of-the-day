import 'package:flutter/painting.dart';

abstract final class AppColors {
  /// VGA-палитра 16 цветов ANSI; индексы используются движком отрисовки поля.
  static const List<Color> ansi = [
    Color(0xFF000000),
    Color(0xFFAA0000),
    Color(0xFF00AA00),
    Color(0xFFAA5500),
    Color(0xFF0000AA),
    Color(0xFFAA00AA),
    Color(0xFF00AAAA),
    Color(0xFFAAAAAA),
    Color(0xFF555555),
    Color(0xFFFF5555),
    Color(0xFF55FF55),
    Color(0xFFFFFF55),
    Color(0xFF5555FF),
    Color(0xFFFF55FF),
    Color(0xFF55FFFF),
    Color(0xFFFFFFFF),
  ];

  static const background = Color(0xFF000000);
  static const text = Color(0xFFAAAAAA);
  static const accent = Color(0xFFFFFF55);
}
