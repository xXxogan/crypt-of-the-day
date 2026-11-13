import 'package:crypt_of_the_day/features/game/presentation/flame/field_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('narrow layouts aim at 40 columns, wide at 80', () {
    expect(FieldMetrics.narrowBreakpoint, 600);
    expect(FieldMetrics.fontSize(375, narrow: true), closeTo(375 / 40 / 0.6, 1e-9));
    expect(FieldMetrics.fontSize(920, narrow: false), closeTo(920 / 80 / 0.6, 1e-9));
  });

  test('font size is clamped to 12..24', () {
    expect(FieldMetrics.fontSize(200, narrow: true), 12);
    expect(FieldMetrics.fontSize(1600, narrow: false), 24);
    expect(FieldMetrics.fontSize(0, narrow: true), 12);
  });

  test('field width is the whole width when narrow and minus the side panel when wide', () {
    expect(FieldMetrics.fieldWidth(375), 375);
    expect(FieldMetrics.fieldWidth(1200), 1200 - FieldMetrics.sidePanelWidth);
    expect(FieldMetrics.isNarrow(599), isTrue);
    expect(FieldMetrics.isNarrow(600), isFalse);
  });
}
