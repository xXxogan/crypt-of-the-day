import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_theme.dart';
import 'ascii_grid.dart';

/// Растр поля перестраивается только в [update]; в кадре — один drawImageRect.
/// Текст на каждую клетку каждый кадр на web даёт 14–15 fps (спайк S-02).
class FieldRenderer {
  final Map<int, TextPainter> _glyphs = {};
  ui.Image? _image;
  double _fontSize = 0;
  Size _cell = Size.zero;
  Size _size = Size.zero;

  Size get cell => _cell;

  void update(AsciiGrid grid, double fontSize, double devicePixelRatio) {
    if (fontSize != _fontSize) {
      _clearGlyphs();
      _fontSize = fontSize;
      final probe = TextPainter(
        text: TextSpan(text: 'M', style: _style(AppColors.text)),
        textDirection: .ltr,
      )..layout();
      _cell = Size(probe.width, probe.height);
      probe.dispose();
    }
    _size = Size(grid.width * _cell.width, grid.height * _cell.height);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(devicePixelRatio);
    canvas.drawRect(Offset.zero & _size, Paint()..color = AppColors.background);
    for (var y = 0; y < grid.height; y++) {
      for (var x = 0; x < grid.width; x++) {
        final i = y * grid.width + x;
        final code = grid.codes[i];
        if (code == 0x20 || code == 0) continue;
        _glyph(code, grid.colors[i]).paint(canvas, Offset(x * _cell.width, y * _cell.height));
      }
    }
    final picture = recorder.endRecording();
    _image?.dispose();
    _image = picture.toImageSync((_size.width * devicePixelRatio).ceil(), (_size.height * devicePixelRatio).ceil());
    picture.dispose();
  }

  void render(Canvas canvas, Offset origin) {
    final image = _image;
    if (image == null) return;
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      origin & _size,
      Paint()..filterQuality = .none,
    );
  }

  void dispose() {
    _clearGlyphs();
    _image?.dispose();
    _image = null;
  }

  TextPainter _glyph(int code, int color) => _glyphs.putIfAbsent(code << 5 | color, () {
    final base = AppColors.ansi[color & 0x0F];
    final paint = color & AsciiGrid.dimBit != 0 ? base.withValues(alpha: 0.4) : base;
    return TextPainter(
      text: TextSpan(text: String.fromCharCode(code), style: _style(paint)),
      textDirection: .ltr,
    )..layout();
  });

  TextStyle _style(Color color) => TextStyle(fontFamily: AppTheme.fontFamily, fontSize: _fontSize, color: color);

  void _clearGlyphs() {
    for (final painter in _glyphs.values) {
      painter.dispose();
    }
    _glyphs.clear();
  }
}
