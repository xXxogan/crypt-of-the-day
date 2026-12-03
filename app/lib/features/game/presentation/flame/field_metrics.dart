abstract final class FieldMetrics {
  static const narrowBreakpoint = 600.0;
  static const sidePanelWidth = 280.0;
  static bool isNarrow(double width) => width < narrowBreakpoint;

  static double fieldWidth(double width) => isNarrow(width) ? width : width - sidePanelWidth;

  // Scale the 56-unit diamond and the creature together. Narrow screens
  // show nearby decisions; wider screens reveal more of the explored map.
  static double scale(double fieldWidth, {required bool narrow}) =>
      (fieldWidth / (narrow ? 7 * 56 : 16 * 56)).clamp(0.85, 1.4);
}
