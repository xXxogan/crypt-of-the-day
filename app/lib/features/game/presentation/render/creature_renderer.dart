import 'dart:ui' as ui;

import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/painting.dart';

import '../../../../app/theme/app_theme.dart';

/// Each mark has its own ink and a darker body, like lettering cut into a print.
typedef _Ink = ({String glyph, int paper, int ink});

const Map<String, _Ink> _inks = {
  'd': (glyph: '/', paper: 0xFF262124, ink: 0xFF4D3931),
  'b': (glyph: '=', paper: 0xFF493229, ink: 0xFF9C6946),
  'B': (glyph: '#', paper: 0xFF76533D, ink: 0xFFD29B61),
  's': (glyph: '+', paper: 0xFF843C30, ink: 0xFFC66442),
  'S': (glyph: '/', paper: 0xFFB34F35, ink: 0xFFFA9861),
  'v': (glyph: '/', paper: 0xFF29444D, ink: 0xFF50707A),
  'V': (glyph: '#', paper: 0xFF4D707C, ink: 0xFFABCCD0),
  'i': (glyph: '=', paper: 0xFF86877C, ink: 0xFFE0D3AA),
  'I': (glyph: '/', paper: 0xFFC1BFAC, ink: 0xFFFFEDCA),
  'f': (glyph: ':', paper: 0xFFBC8351, ink: 0xFFECB880),
  'F': (glyph: '+', paper: 0xFFE6B87E, ink: 0xFFFFDFAC),
  'e': (glyph: '.', paper: 0xFF231A17, ink: 0xFF291C19),
  'a': (glyph: '#', paper: 0xFFBE792B, ink: 0xFFF6BA56),
  'A': (glyph: '*', paper: 0xFFF8C565, ink: 0xFFFFF2B3),
  'g': (glyph: '/', paper: 0xFF465539, ink: 0xFF829855),
  'G': (glyph: '+', paper: 0xFF82964F, ink: 0xFFC7C680),
  'o': (glyph: '#', paper: 0xFF65564D, ink: 0xFFAD8B61),
  'O': (glyph: '/', paper: 0xFF978367, ink: 0xFFD5B688),
  'p': (glyph: ':', paper: 0xFFAE786C, ink: 0xFFE6AD94),
  'r': (glyph: '*', paper: 0xFFDB7944, ink: 0xFFFFBE7E),
};

// Rows are drawn from the crown toward the feet. The hero carries a lantern
// in the near hand. The empty columns between the legs survive every pose.
const _hero = [
  '        vVV',
  '       vVVVv',
  '      vViiVVv',
  '      vVddeIv',
  '      vFefFfv',
  '       fFFff',
  '       bffbs',
  '     vVSSSSvV',
  '    vVVvssvViV',
  '    VvvVvViIiv',
  '   vvssvViiVvB',
  '   vsssvvVVv BF',
  '   ssssvvVVv FFba',
  '  sSsssbBaaBb  ab',
  '  ssssvvvbvvv b  b',
  '  svvsvVvbvVv baAb',
  '     vVvb  vvbAAbb',
  '     vVb   vvbbaab',
  '     bBb   bBb',
  '     bdb   bdb',
  '    bBbb   bbBb',
];
const _goblin = [
  '      ggGg',
  '   G  gGGGGg   G',
  '   gGgGGGGGGggGg',
  '    gGgerrgeGGg',
  '     ggGGGgGGg',
  '       gGGGGg',
  '       GgIIg',
  '     bbsgggs',
  '    ggBssssbb',
  '   GGgbssbsbgG',
  '   Gg bBbbBbgG',
  '  gG  bbabbb gG I',
  '  gg  ssbssb  gIi',
  '      gbbsbg  gI',
  '     gGg   gGg',
  '     bbg   gbb',
  '    bBBb   bbBb',
];
const _orc = [
  '        ooOOo',
  '       oOOOOOo',
  '       OorOreo',
  '      ooOOOOOoo',
  '      OObbbbeOO',
  '       OOOOood',
  '   iIiibssssbbiI',
  '  iiViIisssbiIIVii',
  '  iVVooVVbbViVoooV',
  ' OOOOoodVVVVvoOOOo',
  ' oOOo osvVVss oOOo',
  ' oood sssVsss  ooO',
  ' bBBb ssssssbb bBbb',
  ' bBBb bbBaaBbb bBBb',
  '  OO  sssbsssb  OO',
  '     bsosbbosob',
  '     oOob  boOo',
  '     oOob  boOo',
  '     bBbb  bbBb',
  '    bBBbb  bbBBb',
];
const _rat = [
  '        oOOo',
  '      oOOOOOoo',
  '     oOOOooOOOO',
  '    oOOooOOOOOrO',
  '    oOOOOoooOOOOO',
  '    ooOOOobbb oOOp',
  '     bOOob   ob',
  '      bppb   bpp',
];

class CreatureRenderer {
  static const _step = 2.0;
  static const _rowHeight = 2.15;
  static const _motion = [0.0, 0.45, 0.8, 0.45, 0.0, -0.3, -0.55, -0.3];
  static const _spriteBounds = Rect.fromLTRB(-22, -47, 21, 2);
  static const _rasterScale = 4.0;
  static const _sourceRect = Rect.fromLTWH(0, 0, 43 * _rasterScale, 49 * _rasterScale);
  final _frames = <(MonsterKind?, int), ui.Image>{};
  final _letters = <String, TextPainter>{};
  final _insignia = <MonsterKind?, TextPainter>{};
  final _spritePaint = Paint()..filterQuality = FilterQuality.low;

  void draw(Canvas canvas, MonsterKind? kind, double seconds, {int phase = 0}) {
    final pace = switch (kind) {
      null => 3.0,
      MonsterKind.rat => 4.2,
      MonsterKind.goblin => 3.5,
      MonsterKind.orc => 2.2,
    };
    final frame = ((seconds * pace).floor() + phase) % _motion.length;
    final image = _frames.putIfAbsent((kind, frame), () => _rasterize(kind, frame));
    canvas.drawImageRect(image, _sourceRect, _spriteBounds, _spritePaint);
  }

  ui.Image _rasterize(MonsterKind? kind, int frame) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(_rasterScale)
      ..translate(-_spriteBounds.left, -_spriteBounds.top);
    final rows = switch (kind) {
      null => _hero,
      MonsterKind.rat => _rat,
      MonsterKind.goblin => _goblin,
      MonsterKind.orc => _orc,
    };
    final lift = _motion[frame];
    final paint = Paint();
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, -1.2), width: kind == MonsterKind.orc ? 35 : 26, height: 5),
      paint..color = const Color(0x88251B18),
    );
    if (kind == MonsterKind.rat) {
      final tail = Path()
        ..moveTo(-9, -6)
        ..cubicTo(-15, -5, -20, -8 + lift * 2, -18, -12 + lift * 3)
        ..quadraticBezierTo(-17, -15 + lift * 2, -20, -14 + lift * 4);
      canvas.drawPath(
        tail,
        paint
          ..color = const Color(0xFFBF8774)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35,
      );
      paint.style = PaintingStyle.fill;
    }
    for (var y = 0; y < rows.length; y++) {
      // Lower legs stay planted. Breathing tapers through the waist.
      final upper = ((rows.length - 4 - y) / 4).clamp(0.0, 1.0);
      for (var x = 0; x < rows[y].length; x++) {
        var letter = rows[y][x];
        if (letter == ' ') continue;
        var dx = (x - 9) * _step;
        var dy = (y - rows.length) * _rowHeight - lift * upper;
        if (kind == MonsterKind.goblin) {
          dx += lift * upper;
          if (letter == 'r' && frame == 6) letter = 'g';
        } else if (kind == null && x < 6 && y > 9 && y < 16) {
          dx += lift * (y - 9) / 6;
        } else if (kind == null && x >= 14 && y >= 12 && y <= 17) {
          dy -= lift;
        }
        final ink = _inks[letter]!;
        canvas.drawRect(Rect.fromLTWH(dx, dy, _step + 0.05, _rowHeight + 0.08), paint..color = Color(ink.paper));
        final glyph = _letters.putIfAbsent(letter, () {
          return TextPainter(
            text: TextSpan(
              text: ink.glyph,
              style: TextStyle(fontFamily: AppTheme.fontFamily, fontSize: 2.65, height: 1, color: Color(ink.ink)),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
        });
        glyph.paint(canvas, Offset(dx + (_step - glyph.width) / 2, dy + (_rowHeight - glyph.height) / 2));
      }
    }
    if (kind == MonsterKind.rat) {
      final earLift = lift * 0.75;
      for (final ear in [Offset(9.5, -14.6 - earLift), Offset(6.9, -14.1 - earLift)]) {
        canvas.drawOval(Rect.fromCenter(center: ear, width: 3.4, height: 4), paint..color = const Color(0xFF9D8273));
        canvas.drawOval(Rect.fromCenter(center: ear, width: 1.95, height: 2.4), paint..color = const Color(0xFFDCA18B));
      }
      paint
        ..color = const Color(0xFFC9A489)
        ..strokeWidth = 0.35;
      canvas.drawLine(const Offset(15.25, -6.1), const Offset(20.5, -8.2), paint);
      canvas.drawLine(const Offset(15.25, -5.6), const Offset(20.5, -5.8), paint);
    } else if (kind == MonsterKind.orc) {
      canvas.save();
      canvas.translate(0, -lift);
      for (final (x, side) in [(-3.2, -1.0), (7.1, 1.0)]) {
        final tusk = Path()
          ..moveTo(x - 1.35, -32.8)
          ..quadraticBezierTo(x - 1.1, -34.7, x + side * 1.2, -37.2)
          ..quadraticBezierTo(x + 1.25, -35.1, x + 1.5, -33.3)
          ..close();
        canvas.drawPath(tusk, paint..color = const Color(0xFFFFE8B8));
      }
      canvas.restore();
    }
    final (origin, color) = switch (kind) {
      null => (const Offset(-2.5, -26), const Color(0xFFFFE5A9)),
      MonsterKind.goblin => (const Offset(-3, -20), const Color(0xFFDAEA9B)),
      MonsterKind.orc => (const Offset(-2, -24), const Color(0xFFFFD6A9)),
      MonsterKind.rat => (const Offset(-3.5, -13), const Color(0xFFFFDEAC)),
    };
    final insignia = _insignia.putIfAbsent(kind, () {
      return TextPainter(
        text: TextSpan(
          text: kind?.glyph ?? '@',
          style: TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontSize: 7.5,
            fontWeight: FontWeight.bold,
            height: 1,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
    final position = origin.translate(kind == MonsterKind.goblin ? lift : 0, -lift);
    canvas.drawRect((position & insignia.size).inflate(0.15), paint..color = const Color(0xFF3E3430));
    insignia.paint(canvas, position);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(_sourceRect.width.toInt(), _sourceRect.height.toInt());
    } finally {
      picture.dispose();
    }
  }

  void dispose() {
    for (final image in _frames.values) {
      image.dispose();
    }
    _frames.clear();
    for (final glyph in _letters.values) {
      glyph.dispose();
    }
    _letters.clear();
    for (final insignia in _insignia.values) {
      insignia.dispose();
    }
    _insignia.clear();
  }
}
