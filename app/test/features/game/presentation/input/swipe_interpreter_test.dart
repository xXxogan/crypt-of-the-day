import 'dart:math' as math;

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/features/game/presentation/input/swipe_interpreter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('swipe directions follow floor axes and diagonals', () {
    final expected = {
      const Offset(56, 0): Direction.e,
      const Offset(56, 56): Direction.se,
      const Offset(0, 26): Direction.s,
      const Offset(-56, 56): Direction.sw,
      const Offset(-56, 0): Direction.w,
      const Offset(-56, -56): Direction.nw,
      const Offset(0, -26): Direction.n,
      const Offset(56, -56): Direction.ne,
    };
    expected.forEach((delta, direction) {
      expect(SwipeInterpreter.directionOf(delta), direction, reason: '$delta');
    });
  });

  test('small deviations from a horizontal swipe still cross a shared edge', () {
    expect(SwipeInterpreter.directionOf(const Offset(28, 11)), Direction.e);
    expect(SwipeInterpreter.directionOf(const Offset(28, -11)), Direction.e);
    expect(SwipeInterpreter.directionOf(Offset.fromDirection(math.pi / 7, 100)), Direction.se);
  });

  test('too short is ignored', () {
    expect(SwipeInterpreter.directionOf(const Offset(23, 0)), isNull);
    expect(SwipeInterpreter.directionOf(const Offset(24, 0)), Direction.e);
    expect(SwipeInterpreter.directionOf(Offset.zero), isNull);
  });
}
