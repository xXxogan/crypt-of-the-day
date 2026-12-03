import 'dart:ui';

/// Что лежит поверх поля: D-pad в правом нижнем углу и полосы HUD/журнала сверху и снизу.
/// [focusOnCenter] — держать `@` в центре всего поля, а не свободной от оверлеев зоны.
typedef FieldOverlay = ({Size dpad, double top, double bottom, bool focusOnCenter});

abstract final class CameraMath {
  static const FieldOverlay noOverlay = (dpad: Size.zero, top: 0, bottom: 0, focusOnCenter: false);

  /// Полоса поля над D-pad или слева от него (какая больше по площади) без полос [top] и [bottom].
  static Rect safeArea(Size field, Size dpad, {double margin = 12, double top = 0, double bottom = 0}) {
    final bands = Rect.fromLTRB(0, top, field.width, field.height - bottom);
    if (dpad.isEmpty) return (Offset.zero & field).intersect(bands);
    final above = Size(field.width, (field.height - dpad.height - margin).clamp(0, field.height));
    final left = Size((field.width - dpad.width - margin).clamp(0, field.width), field.height);
    final best = above.width * above.height >= left.width * left.height ? above : left;
    final available = (Offset.zero & best).intersect(bands);
    return available.isEmpty ? Offset.zero & field : available;
  }
}
