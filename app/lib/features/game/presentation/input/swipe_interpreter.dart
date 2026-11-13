import 'dart:math' as math;
import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';

abstract final class SwipeInterpreter {
  static const minDistance = 24.0;

  // По часовой от востока: на экране y растёт вниз.
  static const _sectors = [
    Direction.e,
    Direction.se,
    Direction.s,
    Direction.sw,
    Direction.w,
    Direction.nw,
    Direction.n,
    Direction.ne,
  ];

  static Direction? directionOf(Offset delta) {
    if (delta.distance < minDistance) return null;
    final degrees = math.atan2(delta.dy, delta.dx) * 180 / math.pi;
    return _sectors[((degrees + 22.5) / 45).floor() % 8];
  }
}
