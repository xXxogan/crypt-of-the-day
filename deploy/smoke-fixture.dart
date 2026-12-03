import 'dart:convert';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';

void main() {
  const fixture = twoFloorReference;
  final record = RunRecord.decode(fixture.encoded);
  final session = GameSession.replay(record.daySeed, record.actions);

  print(
    jsonEncode({
      'seed': record.daySeed,
      'rules': RunRecord.formatVersion,
      'record': fixture.encoded,
      'score': session.state.score,
      'depth': session.state.floorNumber,
      'kills': session.state.killed.length,
      'status': fixture.expectedStatus.name,
      'state_hash': fixture.expectedHash
          .toRadixString(16)
          .padLeft(8, '0')
          .toUpperCase(),
    }),
  );
}
