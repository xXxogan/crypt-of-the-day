import 'dart:convert';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/local_attempts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('prerelease checkpoints cannot occupy the current save slot', () async {
    final storage = MemoryAttemptStorage();
    final attempts = LocalAttempts('test-server', storage: storage);
    final date = DateTime.utc(2026, 12, 2);
    final oldKey = jsonEncode(['test-server', 'account', date.toIso8601String()]);
    const oldCheckpoint = '{"revision":4,"record":"2:00000003:8888"}';
    await storage.replace(oldKey, expected: null, value: oldCheckpoint);

    expect(await attempts.previousDates('account', DateTime.utc(2026, 12, 3)), isEmpty);
    final current = await attempts.open(
      'account',
      DailyAttempt('new-attempt', date, 3),
      startKey: await attempts.intent('account', date),
    );
    expect(current.restore().session.state.vial, const Pos(57, 19));
    expect(await storage.read(oldKey), oldCheckpoint);
  });

  test('saved revisions cannot be overwritten by a stale copy and restore the exact game', () async {
    final storage = MemoryAttemptStorage();
    final attempts = LocalAttempts('test-server', storage: storage);
    final date = DateTime.utc(2026, 11, 25);
    final remote = DailyAttempt('attempt', date, 0);
    final intended = await attempts.intent('account', date);
    final active = await attempts.open('account', remote, startKey: intended);
    final stale = await attempts.open('account', remote);
    final game = active.restore().session..apply(const Wait());

    await active.save(game);
    await expectLater(stale.save(game), throwsA(isA<AttemptStorageError>()));
    final restored = await LocalAttempts('test-server', storage: storage).open('account', remote);
    expect(restored.restore().session.stateHash(), game.stateHash());
    expect(restored.restore().session.state.turn, 1);
    await expectLater(attempts.open('different-account', remote), throwsA(isA<MissingAttemptError>()));
    expect(await attempts.intent('account', date, create: false), isNull);
  });
}
