abstract final class FieldMetrics {
  static const narrowBreakpoint = 600.0;
  static const sidePanelWidth = 280.0;
  static const minFontSize = 12.0;
  static const maxFontSize = 24.0;

  /// Ширина глифа JetBrains Mono — 600/1000 em (замер fontTools в спайке S-02).
  static const glyphAdvance = 0.6;

  static bool isNarrow(double width) => width < narrowBreakpoint;

  static double fieldWidth(double width) => isNarrow(width) ? width : width - sidePanelWidth;

  /// На телефоне видно ~40 колонок, на широком экране — вся карта в 80.
  static double fontSize(double fieldWidth, {required bool narrow}) {
    final targetColumns = narrow ? 40 : 80;
    return (fieldWidth / targetColumns / glyphAdvance).clamp(minFontSize, maxFontSize);
  }
}
