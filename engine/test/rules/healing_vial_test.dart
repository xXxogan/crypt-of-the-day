import 'package:crypt_engine/crypt_engine.dart';
import 'package:test/test.dart';

void main() {
  test('the default game has a vial and accepts only the current record format', () {
    expect(GameSession.start(3).state.vial, const Pos(57, 19));
    expect(() => RunRecord.decode('2:00000003:8'), throwsFormatException);
    expect(() => RunRecord.decode('00000003:8'), throwsFormatException);
    expect(const RunRecord(3, [Wait()]).encode(), '3:00000003:8');
  });

  test('the vial is consumed on the movement turn and both snapshots restore', () {
    final record = RunRecord.decode(
      '3:00000003:345444444444444443222122222223221000'
      '001112222222222222222100000000007793454443'
      '222222222100000000000000000011222222222222222222222222222222222222a',
    );
    final game = GameSession.replay(record.daySeed, record.actions.take(35).toList());
    final before = GameSession.deserialize(game.serialize());
    expect(before.state.vial, const Pos(57, 19));
    expect(before.state.playerHp, 16);
    expect(before.stateHash(), 0x84399CC7);

    final accepted = before.apply(record.actions[35]) as Accepted;
    expect(accepted.events.first, isA<PlayerMoved>());
    expect(accepted.events[1], isA<VialPickedUp>().having((event) => event.restoredHp, 'restoredHp', 4));
    expect(before.state.turn, 36);
    final after = GameSession.deserialize(before.serialize());
    expect(after.state.vial, isNull);
    expect(after.state.playerHp, 20);
    expect(after.stateHash(), 0xD2150B13);

    for (final action in record.actions.skip(36)) {
      expect(after.apply(action), isA<Accepted>());
    }
    expect(after.state.status, RunStatus.escaped);
    expect(after.state.score, 215);
    expect(after.stateHash(), 0xB0E38BEE);
  });

  test('vial placement is repeatable and stays on an empty reachable floor cell', () {
    for (final seed in [...List.generate(190, (index) => index), 0xFFFFFFFE, 0xFFFFFFFF]) {
      final state = GameSession.start(seed).state;
      final vial = state.vial!;
      expect(GameSession.start(seed).state.vial, vial, reason: 'seed $seed');
      expect(state.map.at(vial), Tile.floor, reason: 'seed $seed');
      expect(vial, isNot(state.map.entrance), reason: 'seed $seed');
      expect(state.monsters.every((monster) => monster.pos != vial), isTrue);
      expect(Bfs.distances(state.map, state.map.entrance)[vial.y * FloorMap.width + vial.x], greaterThan(0));
    }
  });

  test('the vial heals before monsters attack on the same turn', () {
    final record = RunRecord.decode('3:0000000b:5565766666666666666666666666666670000000000111');
    final game = GameSession.replay(record.daySeed, record.actions.take(45).toList());
    expect(game.state.playerHp, 18);

    final accepted = game.apply(record.actions.last) as Accepted;
    expect(accepted.events, [
      isA<PlayerMoved>(),
      isA<VialPickedUp>().having((event) => event.restoredHp, 'restoredHp', 2),
      isA<MonsterAttacked>().having((event) => event.damage, 'damage', 4),
    ]);
    expect(game.state.turn, 46);
    expect(game.state.playerHp, 16);
    expect(game.state.vial, isNull);
  });

  test('full health spends the vial and returning to the cell cannot heal again', () {
    final record = RunRecord.decode('3:00000000:132122221000000000000000001');
    final game = GameSession.replay(record.daySeed, record.actions.take(26).toList());
    final vial = game.state.vial;
    expect(game.state.playerHp, 20);
    final move = record.actions.last as Move;
    final pickedUp = game.apply(move) as Accepted;
    expect(pickedUp.events.whereType<VialPickedUp>().single.restoredHp, 0);
    expect(game.state.vial, isNull);
    game.apply(Move(Direction.values[(move.direction.index + 4) % 8]));
    final returned = game.apply(move) as Accepted;
    expect(game.state.playerPos, vial);
    expect(returned.events.whereType<VialPickedUp>(), isEmpty);
    expect(game.state.playerHp, 20);
  });
}
