import 'dart:math' as math;
import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';

import '../../../../app/theme/app_theme.dart';
import '../flame/isometric_field.dart';
import 'screen_builder.dart';

/// Геометрия одной клетки. Начало координат — центр ромба на уровне пола.
class CryptTerrain {
  final _tiles = <(Tile, int, bool, bool, int, int), Picture>{};
  final _letters = <(String, double, Color), Paragraph>{};

  static double wallHeight(bool tall) => tall ? 37 : 5;

  static const campfireOffset = Offset(8, 1);

  static double torchFlicker(double seconds, int variation) {
    final phase = (variation % 59) * .71;
    return math.sin(seconds * 5 + phase) * .6 + math.sin(seconds * 9 - phase) * .4;
  }

  void tile(
    Canvas canvas,
    Tile tile, {
    required int variation,
    required bool dim,
    required bool tall,
    int thresholdEdges = 0,
    int corridorEdges = 0,
  }) {
    final seed = variation % 16;
    final picture = _tiles.putIfAbsent((tile, seed, dim, tile == Tile.wall && tall, thresholdEdges, corridorEdges), () {
      final recorder = PictureRecorder();
      final stone = _Stone(Canvas(recorder), dim);
      if (tile == Tile.wall) {
        _wall(stone, seed, tall);
      } else {
        _floor(stone, seed);
        if (thresholdEdges != 0 || corridorEdges != 0) _passage(stone, thresholdEdges, corridorEdges);
        if (tile == Tile.stairsDown) _stairs(stone);
        if (tile == Tile.campfire) _firePit(stone);
      }
      return recorder.endRecording();
    });
    canvas.drawPicture(picture);
  }

  void _floor(_Stone s, int seed) {
    const slabs = [0xff322b2b, 0xff362e2b, 0xff352e2d, 0xff30292a];
    s.polygon(const [Offset(-28, 0), Offset(0, -13), Offset(28, 0), Offset(0, 13)], slabs[seed % 4]);
    s.line(-28, 0, 0, 13, 0xff514339, .55);
    s.line(0, 13, 28, 0, 0xff554439, .55);

    // Редкие знаки и насечки остаются внутри контура плиты.
    for (var i = 0; i < 3; i++) {
      final x = ((seed * 7 + i * 13) % 27 - 13).toDouble();
      final y = ((seed * 11 + i * 7) % 11 - 5).toDouble();
      s.line(x, y, x + (i == 1 ? 2.6 : .6), y - .2, 0xff645045, .42);
    }
    if (seed % 5 == 0) {
      _glyph(s, seed.isEven ? ':' : '.', 5, 0xff655345, -7, -2);
    }
  }

  void _passage(_Stone s, int thresholdEdges, int corridorEdges) {
    for (final edge in PassageEdge.values) {
      final midpoint = Offset(
        (edge.dx - edge.dy) * IsometricField.halfWidth / 2,
        (edge.dx + edge.dy) * IsometricField.halfHeight / 2,
      );
      final along = Offset(midpoint.dx, -midpoint.dy);
      if ((corridorEdges & edge.mask) != 0) {
        final margin = along * .27;
        s.polygon([midpoint - margin, midpoint + margin, margin, -margin], 0xff47392f);
      }
      if ((thresholdEdges & edge.mask) != 0) {
        final outer = midpoint * .96;
        final inner = midpoint * .69;
        final span = along * .78;
        s.polygon([outer - span, outer + span, inner + span, inner - span], 0xff9b7250);
        s.line((inner - span).dx, (inner - span).dy, (inner + span).dx, (inner + span).dy, 0xffbf966f, .8);
      }
    }
    if (corridorEdges != 0) {
      s.polygon(const [Offset(-7.6, 0), Offset(0, -3.5), Offset(7.6, 0), Offset(0, 3.5)], 0xff47392f);
    }
  }

  void _stairs(_Stone s) {
    const w = 14.0;
    for (var step = 0; step < 3; step++) {
      final x = (step - 1) * 4.0;
      final y = 5.0 - step * 4.2;
      s.polygon([
        Offset(x - w, y),
        Offset(x - 6, y - 3.8),
        Offset(x + w, y + 4.5),
        Offset(x + 6, y + 8.3),
      ], [0xff45372d, 0xff554230, 0xff6a5138][step]);
      s.line(x - w, y, x + 6, y + 8.3, 0xffba9670, .8);
      s.line(x + 6, y + 8.3, x + w, y + 4.5, 0xff927452, .8);
    }
    _glyph(s, '>', 12, 0xffffd18f, 1, -.5);
  }

  void _firePit(_Stone s) {
    s.canvas.save();
    s.canvas.translate(campfireOffset.dx, campfireOffset.dy);
    s.canvas.drawOval(const Rect.fromLTRB(-12, -6, 12, 6), s.fill(0xff8b6b50));
    s.canvas.drawOval(const Rect.fromLTRB(-9, -4, 9, 4), s.fill(0xff382421));
    s.line(-9, -3.8, -3, -5.3, 0xffc49b73, 1);
    s.line(4, 5.2, 9, 3.2, 0xffc49b73, 1);
    s.line(-6.5, -2.4, 6, 2.7, 0xffa36c48, 2);
    s.line(-5.5, 2.7, 6.5, -2.5, 0xffb88659, 2);
    s.canvas.restore();
  }

  void campfire(Canvas canvas, {required double seconds, required int variation}) {
    final s = _Stone(canvas, false);
    final flicker = torchFlicker(seconds, variation);
    s.polygon([
      const Offset(-6.5, 0),
      Offset(-8 + flicker, -7),
      Offset(-4.5 + flicker, -13),
      const Offset(-2.5, -7.5),
      Offset(2.2 * flicker, -20 - 2 * flicker),
      Offset(4.5 + flicker, -12),
      Offset(7 - flicker, -6.5),
      const Offset(5.5, 0),
    ], 0xfff47b31);
    s.polygon([
      const Offset(-4.3, 0),
      Offset(-4 + flicker, -5.4),
      Offset(1.5 * flicker, -13 - flicker),
      const Offset(4, -4.6),
      const Offset(3.8, 0),
    ], 0xffffbd63);
    s.polygon([const Offset(-2.1, 0), Offset(flicker, -7.5), const Offset(2.1, 0)], 0xffffe3a0);
  }

  void _wall(_Stone s, int seed, bool tall) {
    final h = wallHeight(tall);
    // Обе грани используют горизонтальные координаты кладки, затем получают
    // наклон осей карты. Швы соседних клеток сходятся на общей высоте.
    for (final side in [-1, 1]) {
      s.canvas.save();
      s.canvas.translate(side * 14, 6.5);
      s.canvas.skew(0, -side * 13 / 28);
      s.canvas.drawRect(Rect.fromLTRB(-14, -h, 14, 0), s.fill(side == -1 ? 0xff42352f : 0xff372d2b));
      for (var row = 0; row * 10 < h; row++) {
        final y = -row * 10.0;
        s.line(-14, y, 14, y, 0xff685345, .58);
        final joint = row.isEven ? -13.6 : .4;
        s.line(joint, y, joint, math.max(-h, y - 10), 0xff6e5746, .6);
        s.line(joint + 1.4, y - 2, joint + 1.4, math.max(-h, y - 5), 0xff524138, .48);
      }
      if (tall && (seed + side) % 5 == 0) {
        _niche(s);
      } else if (tall) {
        _glyph(s, ". '", 4.5, 0xff78604c, -5, -25);
        _glyph(s, '/.', 4, 0xff705948, 7, -13);
      }
      s.canvas.restore();
    }
    const caps = [0xff514136, 0xff574638, 0xff4c3e35];
    s.polygon([Offset(-28, -h), Offset(0, -13 - h), Offset(28, -h), Offset(0, 13 - h)], caps[seed % 3]);
    s.line(-28, -h, 0, -13 - h, 0xff8f7156, .65);
    s.line(0, -13 - h, 28, -h, 0xff9b7958, .75);
    s.line(-28, -h, 0, 13 - h, 0xff9c7b5d, .95);
    s.line(0, 13 - h, 28, -h, 0xff87684e, .9);
    s.line(-13, -h - 6.9, 15, 6.1 - h, 0xff6b5442, .55);
    if (seed.isEven) _glyph(s, '·', 6, 0xff826750, -3, -h);
  }

  void _niche(_Stone s) {
    s.canvas.drawRect(const Rect.fromLTRB(-8, -27, 8, -11), s.fill(0xff846a56));
    s.canvas.drawRect(const Rect.fromLTRB(-6, -24, 6, -13), s.fill(0xff69574d));
    for (final x in [-3.5, 0.0, 3.5]) {
      s.line(x, -24, x, -13, 0xffb19576, 1.1);
    }
    s.line(-6, -18.5, 6, -18.5, 0xffa98d71, .9);
    s.canvas.drawRect(const Rect.fromLTRB(-9, -28.5, 9, -25.5), s.fill(0xffa28365));
    s.line(-9, -28.5, 9, -28.5, 0xffc7a583, .8);
    s.canvas.drawRect(const Rect.fromLTRB(-9.5, -13, 9.5, -9), s.fill(0xff98795c));
    s.line(-9.5, -13, 9.5, -13, 0xffc2a07d, .85);
  }

  void fixture(
    Canvas canvas, {
    required bool torch,
    required bool rightFace,
    required double seconds,
    required int variation,
  }) {
    final side = rightFace ? 1 : -1;
    final s = _Stone(canvas, false);
    canvas.save();
    canvas.translate(side * 14, 6.5);
    canvas.skew(0, -side * 13 / 28);
    if (torch) {
      final flicker = torchFlicker(seconds, variation);
      s.line(0, -12, 0, -20, 0xff846746, 1.5);
      s.line(-3.1, -19.6, 3, -19.6, 0xffd49a62, .85);
      s.polygon([
        const Offset(-2.2, -20),
        Offset(-2.8 + flicker, -23),
        Offset(flicker * 2, -29 - flicker * 2),
        Offset(2.6, -24 + flicker),
        const Offset(1.5, -20),
      ], 0xffffa241);
      s.polygon([const Offset(-1.1, -20), Offset(.6 * flicker, -25 - flicker), const Offset(1.1, -20)], 0xffffe3a0);
      s.line(-4.2, -23, -3.7, -25, 0xffc18a55, .55);
    } else {
      final phase = (variation % 59) * .71;
      final wave = math.sin(seconds * 1.8 + phase);
      final hem = math.sin(seconds * 1.8 + phase - .8) * 2.1;
      s.line(-8, -30, 8, -30, 0xffb18b69, .9);
      s.polygon([
        const Offset(-5.7, -29),
        const Offset(5.7, -29),
        Offset(5.5 + wave, -21),
        Offset(5 + hem, -12.5),
        Offset(2 + hem, -14),
        Offset(.5 + hem, -11),
        Offset(-1 + hem, -14.2),
        Offset(-5.7 + hem, -13),
        Offset(-5.8 + wave, -21),
      ], 0xff844d3b);
      for (final x in [-3.9, -1.2, 2.8]) {
        s.line(x, -28, x + wave * .8, -21, 0xffb07352, .63);
        s.line(x + wave * .8, -21, x + hem, -15.5, 0xff683e32, .78);
      }
    }
    canvas.restore();
  }

  void _glyph(_Stone s, String text, double size, int ink, double x, double y) {
    final color = s.color(ink);
    final glyph = _letters.putIfAbsent((text, size, color), () {
      final builder = ParagraphBuilder(ParagraphStyle(fontFamily: AppTheme.fontFamily, fontSize: size))
        ..pushStyle(TextStyle(color: color))
        ..addText(text);
      return builder.build()..layout(const ParagraphConstraints(width: 50));
    });
    s.canvas.drawParagraph(glyph, Offset(x - glyph.longestLine / 2, y - glyph.height / 2));
  }

  void dispose() {
    for (final picture in _tiles.values) {
      picture.dispose();
    }
    for (final glyph in _letters.values) {
      glyph.dispose();
    }
    _tiles.clear();
    _letters.clear();
  }
}

class _Stone {
  _Stone(this.canvas, this.dim);

  final Canvas canvas;
  final bool dim;
  final _paint = Paint();

  Color color(int ink) => dim ? Color.lerp(const Color(0xff100f13), Color(ink), .38)! : Color(ink);

  Paint fill(int ink) => _paint
    ..color = color(ink)
    ..style = PaintingStyle.fill;

  Paint pen(int ink, double width) => _paint
    ..color = color(ink)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width;

  void line(double x, double y, double x2, double y2, int ink, double width) {
    canvas.drawLine(Offset(x, y), Offset(x2, y2), pen(ink, width));
  }

  void polygon(List<Offset> points, int ink) => canvas.drawPath(Path()..addPolygon(points, true), fill(ink));
}
