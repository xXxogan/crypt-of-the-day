import 'dart:typed_data';

class AsciiGrid {
  AsciiGrid(this.width, this.height) : codes = Uint16List(width * height), colors = Uint8List(width * height);

  static const dimBit = 0x10;

  final int width;
  final int height;

  /// UTF-16 код символа клетки; 0x20 — пусто.
  final Uint16List codes;

  /// Биты 0..3 — индекс `AppColors.ansi`, [dimBit] — клетка исследована, но не видна.
  final Uint8List colors;

  void set(int x, int y, String char, int color) {
    final i = y * width + x;
    codes[i] = char.codeUnitAt(0);
    colors[i] = color;
  }
}
