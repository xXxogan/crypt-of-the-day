import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:test/test.dart';

void main() {
  test('there are three reference runs covering death, escape and a long run', () {
    expect(referenceRuns, hasLength(3));
    final outcomes = {for (final r in referenceRuns) r.expectedStatus};
    expect(outcomes, containsAll([RunStatus.dead, RunStatus.escaped]));
    expect(referenceRuns.any((r) => r.record.actions.length >= 1000), isTrue);
  });

  for (final run in referenceRuns) {
    test('reference run ${run.name}: same state hash on this platform', () {
      final record = run.record;
      final session = GameSession.replay(record.daySeed, record.actions);
      expect(session.log, hasLength(record.actions.length), reason: 'every action must be accepted');
      expect(session.state.status, run.expectedStatus);
      expect(session.state.turn, record.actions.length);
      expect(session.stateHash().toRadixString(16), run.expectedHash.toRadixString(16));
    });
  }
}
