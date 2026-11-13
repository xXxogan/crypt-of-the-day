import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

void main() {
  test('every action survives encode/decode by code', () {
    final actions = [for (final d in Direction.values) Move(d), const Wait(), const Descend()];
    expect([for (final a in actions) a.code], List.generate(10, (i) => i));
    for (final a in actions) {
      expect(GameAction.decode(a.code), a);
    }
  });

  test('unknown code is a format error', () {
    expect(() => GameAction.decode(10), throwsFormatException);
    expect(() => GameAction.decode(-1), throwsFormatException);
  });
}
