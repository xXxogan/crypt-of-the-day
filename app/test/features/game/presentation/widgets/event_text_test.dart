import 'dart:ui';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/event_text.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final ru = lookupAppLocalizations(const Locale('ru'));
  final en = lookupAppLocalizations(const Locale('en'));

  test('monster names are localized', () {
    expect(EventText.monster(ru, .goblin), 'гоблин');
    expect(EventText.monster(en, .orc), 'orc');
  });

  test('every event type maps to its own ru line', () {
    expect(EventText.of(ru, const PlayerAttacked(target: .rat, hit: true, damage: 2)), 'Ты бьёшь: крыса, 2 урона');
    expect(EventText.of(ru, const PlayerAttacked(target: .rat, hit: false, damage: 0)), 'Ты промахиваешься: крыса');
    expect(
      EventText.of(ru, const MonsterAttacked(attacker: .goblin, hit: true, damage: 3)),
      'Гоблин бьёт тебя: 3 урона',
    );
    expect(EventText.of(ru, const MonsterAttacked(attacker: .goblin, hit: false, damage: 0)), 'Гоблин промахивается');
    expect(EventText.of(ru, const MonsterKilled(.orc)), 'Орк погибает');
    expect(EventText.of(ru, const PlayerDied(.orc)), 'Орк убивает тебя');
    expect(EventText.of(ru, const PlayerBumpedWall()), 'Стена.');
    expect(EventText.of(ru, const PlayerDescended()), 'Ты спускаешься…');
    expect(EventText.of(ru, const PlayerFinished()), 'Ты добрался до костра.');
  });

  test('every event type maps to its own en line', () {
    expect(EventText.of(en, const PlayerAttacked(target: .rat, hit: true, damage: 2)), 'You hit the rat: 2 damage');
    expect(EventText.of(en, const PlayerAttacked(target: .rat, hit: false, damage: 0)), 'You miss the rat');
    expect(
      EventText.of(en, const MonsterAttacked(attacker: .goblin, hit: true, damage: 3)),
      'Goblin hits you: 3 damage',
    );
    expect(EventText.of(en, const MonsterAttacked(attacker: .goblin, hit: false, damage: 0)), 'Goblin misses you');
    expect(EventText.of(en, const MonsterKilled(.orc)), 'Orc dies');
    expect(EventText.of(en, const PlayerDied(.orc)), 'Orc kills you');
    expect(EventText.of(en, const PlayerBumpedWall()), 'A wall.');
    expect(EventText.of(en, const PlayerDescended()), 'You descend…');
    expect(EventText.of(en, const PlayerFinished()), 'You reached the campfire.');
  });

  test('moves and waits are not logged', () {
    expect(EventText.of(ru, const PlayerMoved(Pos(1, 1))), isNull);
    expect(EventText.of(ru, const PlayerWaited()), isNull);
  });

  test('a vial reports actual healing or full health', () {
    expect(EventText.of(ru, const VialPickedUp(4)), 'Флакон лечения: +4 HP');
    expect(EventText.of(en, const VialPickedUp(6)), 'Healing vial: +6 HP');
    expect(EventText.of(ru, const VialPickedUp(0)), 'Флакон потрачен. Здоровье полное.');
  });

  test('russian damage agrees with the number: 1 урон, 2 урона, 5 урона', () {
    expect(EventText.of(ru, const PlayerAttacked(target: .rat, hit: true, damage: 1)), 'Ты бьёшь: крыса, 1 урон');
    expect(EventText.of(ru, const PlayerAttacked(target: .rat, hit: true, damage: 2)), 'Ты бьёшь: крыса, 2 урона');
    expect(EventText.of(ru, const MonsterAttacked(attacker: .orc, hit: true, damage: 1)), 'Орк бьёт тебя: 1 урон');
    expect(EventText.of(ru, const MonsterAttacked(attacker: .orc, hit: true, damage: 5)), 'Орк бьёт тебя: 5 урона');
  });
}
