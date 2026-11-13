import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/src/core/xorshift32.dart';
import 'package:crypt_engine/src/rules/combat.dart';
import 'package:test/test.dart';

void main() {
  test('hit roll comes first, damage is rolled only on a hit', () {
    final rng = Xorshift32(42);
    final mirror = Xorshift32(42);
    for (var i = 0; i < 200; i++) {
      final roll = Combat.roll(rng, toHit: 60, damageMin: 1, damageMax: 3);
      final hit = mirror.nextInt(100) < 60;
      expect(roll.hit, hit);
      expect(roll.damage, hit ? mirror.range(1, 3) : 0);
    }
    expect(rng.state, mirror.state);
  });

  test('damage stays inside the range and both outcomes occur', () {
    final rng = Xorshift32(7);
    final rolls = [for (var i = 0; i < 300; i++) Combat.roll(rng, toHit: 50, damageMin: 2, damageMax: 5)];
    expect(rolls.any((r) => r.hit), isTrue);
    expect(rolls.any((r) => !r.hit), isTrue);
    for (final r in rolls.where((r) => r.hit)) {
      expect(r.damage, inInclusiveRange(2, 5));
    }
  });

  test('toHit 100 always hits, 0 never hits', () {
    final rng = Xorshift32(3);
    for (var i = 0; i < 100; i++) {
      expect(Combat.roll(rng, toHit: 100, damageMin: 1, damageMax: 1).hit, isTrue);
      expect(Combat.roll(rng, toHit: 0, damageMin: 1, damageMax: 1).hit, isFalse);
    }
  });

  test('kind helpers use entity stats', () {
    final rng = Xorshift32(5);
    final r = Combat.playerAttack(rng);
    if (r.hit) expect(r.damage, inInclusiveRange(Player.damageMin, Player.damageMax));
    final m = Combat.monsterAttack(rng, MonsterKind.orc);
    if (m.hit) expect(m.damage, inInclusiveRange(2, 5));
  });
}
