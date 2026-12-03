import 'dart:io';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/core/network/attempt_storage_native.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/local_attempts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  setUp(() async => directory = await Directory.systemTemp.createTemp('crypt-attempts-'));
  tearDown(() async => directory.delete(recursive: true));

  FileAttemptStorage storage() => FileAttemptStorage(() async => directory);

  test('independent opens allow just one update against a shared expected value', () async {
    final first = storage();
    final second = storage();
    expect(await first.replace('attempt', expected: null, value: 'initial'), isTrue);

    final written = await Future.wait([
      first.replace('attempt', expected: 'initial', value: 'first'),
      second.replace('attempt', expected: 'initial', value: 'second'),
    ]);

    expect(written, unorderedEquals([true, false]));
    expect(await storage().read('attempt'), written.first ? 'first' : 'second');
  });

  test('reopening recovers terminal commands and isolates the account and server', () async {
    final fixture = twoFloorReference.record;
    final date = DateTime.utc(2026, 11, 25);
    final remote = DailyAttempt('attempt', date, fixture.daySeed);
    final attempts = LocalAttempts('server', storage: storage());
    final intent = await attempts.intent('account', date);
    final active = await attempts.open('account', remote, startKey: intent);
    final session = active.restore().session;
    for (final action in fixture.actions) {
      expect(session.apply(action), isA<Accepted>());
      await active.save(session);
    }

    final reopened = LocalAttempts('server', storage: storage());
    final recovered = (await reopened.open('account', remote)).restore().session;
    expect(recovered.state.status, RunStatus.escaped);
    expect(recovered.stateHash(), session.stateHash());
    expect(recovered.log.length, fixture.actions.length);
    await expectLater(reopened.open('another-account', remote), throwsA(isA<MissingAttemptError>()));
    await expectLater(
      LocalAttempts('another-server', storage: storage()).open('account', remote),
      throwsA(isA<MissingAttemptError>()),
    );
  });

  test('a failed update leaves the last committed value readable', () async {
    final first = storage();
    expect(await first.replace('attempt', expected: null, value: 'initial'), isTrue);
    final obstruction = await Directory('${directory.path}/attempts.next').create();

    await expectLater(
      first.replace('attempt', expected: 'initial', value: 'next'),
      throwsA(isA<AttemptStorageError>()),
    );
    expect(await storage().read('attempt'), 'initial');

    await obstruction.delete();
    expect(await storage().replace('attempt', expected: 'initial', value: 'next'), isTrue);
  });
}
