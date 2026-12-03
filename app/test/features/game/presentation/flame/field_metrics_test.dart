import 'package:crypt_of_the_day/features/game/presentation/flame/field_metrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('narrow layouts aim at 7 diamonds, wide at 16', () {
    expect(FieldMetrics.narrowBreakpoint, 600);
    expect(FieldMetrics.scale(375, narrow: true), closeTo(375 / (7 * 56), 1e-9));
    expect(FieldMetrics.scale(920, narrow: false), closeTo(920 / (16 * 56), 1e-9));
  });

  test('scene scale preserves readable figures on small screens', () {
    expect(FieldMetrics.scale(200, narrow: true), 0.85);
    expect(FieldMetrics.scale(1600, narrow: false), 1.4);
    expect(FieldMetrics.scale(0, narrow: true), 0.85);
  });

  test('field width is the whole width when narrow and minus the side panel when wide', () {
    expect(FieldMetrics.fieldWidth(375), 375);
    expect(FieldMetrics.fieldWidth(1200), 1200 - FieldMetrics.sidePanelWidth);
    expect(FieldMetrics.isNarrow(599), isTrue);
    expect(FieldMetrics.isNarrow(600), isFalse);
  });
}
