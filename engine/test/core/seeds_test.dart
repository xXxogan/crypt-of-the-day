import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

void main() {
  test('floor — эталоны S-01', () {
    expect(Seeds.floor(20260101, 3), 0xB258364E);
    expect(Seeds.floor(0xFFFFFFFF, 255), 0x83A3362E);
  });

  test('потоки различаются и детерминированы', () {
    final s = Seeds.floor(20260101, 1);
    final all = [for (final k in RngStream.values) Seeds.stream(s, k)];
    expect(all.toSet().length, RngStream.values.length);
    expect(Seeds.stream(s, RngStream.map), all[0]);
  });
}
