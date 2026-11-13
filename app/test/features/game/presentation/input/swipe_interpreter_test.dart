import 'dart:math' as math;

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/features/game/presentation/input/swipe_interpreter.dart';
import 'package:flutter_test/flutter_test.dart';

// Screen coordinates: y points down, so +90 degrees is "south".
Offset _at(double degrees, [double length = 100]) => Offset.fromDirection(degrees * math.pi / 180, length);

void main() {
  test('eight directions by angle', () {
    final expected = {
      0.0: Direction.e,
      45.0: Direction.se,
      90.0: Direction.s,
      135.0: Direction.sw,
      180.0: Direction.w,
      -135.0: Direction.nw,
      -90.0: Direction.n,
      -45.0: Direction.ne,
    };
    expected.forEach((angle, direction) {
      expect(SwipeInterpreter.directionOf(_at(angle)), direction, reason: '$angle');
    });
  });

  test('sector lower bound is inclusive', () {
    expect(SwipeInterpreter.directionOf(_at(22.5)), Direction.se);
    expect(SwipeInterpreter.directionOf(_at(22.4)), Direction.e);
    expect(SwipeInterpreter.directionOf(_at(-22.5)), Direction.e);
    expect(SwipeInterpreter.directionOf(_at(-22.6)), Direction.ne);
  });

  test('too short is ignored', () {
    expect(SwipeInterpreter.directionOf(const Offset(23, 0)), isNull);
    expect(SwipeInterpreter.directionOf(const Offset(24, 0)), Direction.e);
    expect(SwipeInterpreter.directionOf(Offset.zero), isNull);
  });
}
