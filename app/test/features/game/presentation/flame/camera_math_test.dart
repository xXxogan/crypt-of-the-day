import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/features/game/presentation/flame/camera_math.dart';
import 'package:crypt_of_the_day/features/game/presentation/flame/isometric_field.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const dpad = Size(176, 236);

  group('safeArea', () {
    test('portrait: strip above the D-pad', () {
      final safe = CameraMath.safeArea(const Size(375, 700), dpad);
      expect(safe, const Rect.fromLTWH(0, 0, 375, 700 - 236 - 12));
    });

    test('landscape: strip left of the D-pad', () {
      final safe = CameraMath.safeArea(const Size(800, 360), dpad);
      expect(safe, const Rect.fromLTWH(0, 0, 800 - 176 - 12, 360));
    });

    test('no D-pad: the whole field', () {
      expect(CameraMath.safeArea(const Size(375, 700), Size.zero), const Rect.fromLTWH(0, 0, 375, 700));
    });
  });

  test('axes project onto different sides of the diamond', () {
    expect(IsometricField.center(const Pos(1, 0)), const Offset(28, 13));
    expect(IsometricField.center(const Pos(0, 1)), const Offset(-28, 13));
    expect(IsometricField.center(const Pos(1, 1)), const Offset(0, 26));
  });

  test('hero remains in the visible area at all four map corners', () {
    for (final size in const [Size(375, 700), Size(932, 390)]) {
      final safe = CameraMath.safeArea(size, dpad, top: 40, bottom: 56);
      final focus = size.width > 600 ? size.center(Offset.zero) : safe.center;
      for (final pos in const [Pos(0, 0), Pos(79, 39), Pos(0, 39), Pos(79, 0)]) {
        final origin = IsometricField.origin(pos, safe: safe, focus: focus, scale: 1.2);
        final feet = origin + IsometricField.center(pos) * 1.2;
        expect(safe.contains(feet), isTrue);
        expect(safe.contains(feet.translate(0, -48 * 1.2)), isTrue);
      }
    }
  });
}
