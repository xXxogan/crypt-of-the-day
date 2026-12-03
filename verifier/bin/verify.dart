import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypt_engine/crypt_engine.dart';

const _maxInputBytes = 16384;
const _maxActions = 10000;
const _deathPositionFlag = '--death-position';

Future<void> main(List<String> arguments) async {
  final Map<String, Object> response;
  try {
    response = _verify(
      await _readRequest(),
      includeDeathPosition: arguments.contains(_deathPositionFlag),
    );
  } on FormatException {
    exitCode = 2;
    stdout.writeln(jsonEncode({'error': 'invalid_record'}));
    return;
  }
  stdout.writeln(jsonEncode(response));
}

Future<Object?> _readRequest() async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in stdin) {
    if (bytes.length + chunk.length > _maxInputBytes) {
      throw const FormatException('Input exceeds byte limit');
    }
    bytes.add(chunk);
  }
  return jsonDecode(utf8.decode(bytes.takeBytes()));
}

Map<String, Object> _verify(
  Object? request, {
  required bool includeDeathPosition,
}) {
  if (request is! Map<String, dynamic> || request.length != 3) {
    throw const FormatException('Expected seed, rules and record');
  }
  final seed = request['seed'];
  final version = request['rules'];
  final encoded = request['record'];
  if (seed is! int ||
      seed < 0 ||
      seed > 0xFFFFFFFF ||
      version is! int ||
      version != RunRecord.formatVersion ||
      encoded is! String) {
    throw const FormatException('Invalid seed, rules or record');
  }

  final record = RunRecord.decode(encoded);
  if (record.daySeed != seed || record.actions.length > _maxActions) {
    throw const FormatException(
      'Record does not match expected seed, rules or action limit',
    );
  }

  final session = GameSession.replay(seed, record.actions);
  final state = session.state;
  if (state.status != RunStatus.dead && state.status != RunStatus.escaped) {
    throw const FormatException('Expected a completed run');
  }

  return {
    'score': state.score,
    'depth': state.floorNumber,
    'kills': state.killed.length,
    'status': state.status.name,
    'state_hash': session
        .stateHash()
        .toRadixString(16)
        .padLeft(8, '0')
        .toUpperCase(),
    if (includeDeathPosition && state.status == RunStatus.dead)
      'death_position': {'x': state.playerPos.x, 'y': state.playerPos.y},
  };
}
