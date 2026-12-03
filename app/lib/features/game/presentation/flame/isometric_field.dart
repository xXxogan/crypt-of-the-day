import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';

abstract final class IsometricField {
  static const halfWidth = 28.0;
  static const halfHeight = 13.0;

  static Offset center(Pos pos) => Offset((pos.x - pos.y) * halfWidth, (pos.x + pos.y) * halfHeight);

  /// The player's feet sit below the focus so the whole standing figure is centred.
  static Offset origin(Pos player, {required Rect safe, required Offset focus, required double scale}) {
    final x = focus.dx.clamp(safe.left, safe.right);
    final y = focus.dy.clamp(safe.top, safe.bottom);
    return Offset(x.toDouble(), y.toDouble() + 19 * scale) - center(player) * scale;
  }
}
