import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypt_engine/reference_runs.dart';
import 'package:test/test.dart';

Future<({int code, String output, String errors})> runVerifier(
  List<int> input, {
  List<String> arguments = const [],
}) async {
  final packageFile = await Isolate.resolvePackageUri(
    Uri.parse('package:crypt_verifier/verify.dart'),
  );
  final process = await Process.start(Platform.resolvedExecutable, [
    packageFile!.resolve('../bin/verify.dart').toFilePath(),
    ...arguments,
  ]);
  final output = process.stdout.transform(utf8.decoder).join();
  final errors = process.stderr.transform(utf8.decoder).join();
  process.stdin.add(input);
  await process.stdin.close();
  return (
    code: await process.exitCode,
    output: await output,
    errors: await errors,
  );
}

List<int> request({
  Object seed = 0,
  Object rules = 3,
  String? record,
  Map<String, Object>? extra,
}) => utf8.encode(
  jsonEncode({
    'seed': seed,
    'rules': rules,
    'record': record ?? twoFloorReference.encoded,
    ...?extra,
  }),
);

void main() {
  const header = '3:00000000:';
  final record = twoFloorReference.encoded;
  final actions = record.substring(header.length);
  // Waiting at the seed-zero entrance leaves the reference route playable.
  final actionsAtLimit = '${'8' * (10000 - actions.length)}$actions';
  final referenceRequest = request();
  final requestAtByteLimit = [
    ...referenceRequest,
    ...List.filled(16384 - referenceRequest.length, 32),
  ];

  test('reports the result of the seed-zero reference run', () async {
    final result = await runVerifier(referenceRequest);

    expect(result.errors, isEmpty);
    expect(result.code, 0);
    expect(jsonDecode(result.output), {
      'score': 205,
      'depth': 2,
      'kills': 1,
      'status': 'escaped',
      'state_hash': 'DAB6FA8F',
    });
    expect(const LineSplitter().convert(result.output), hasLength(1));
  });

  test(
    'verifies a v3 escape with a vial pickup and rejects it under v2',
    () async {
      const record =
          '3:00000003:345444444444444443222122222223221000'
          '001112222222222222222100000000007793454443'
          '222222222100000000000000000011222222222222222222222222222222222222a';
      final result = await runVerifier(
        request(seed: 3, rules: 3, record: record),
      );
      expect(result.code, 0);
      expect(jsonDecode(result.output), {
        'score': 215,
        'depth': 2,
        'kills': 2,
        'status': 'escaped',
        'state_hash': 'B0E38BEE',
      });
      final mismatch = await runVerifier(
        request(seed: 3, rules: 2, record: record),
      );
      expect(mismatch.code, 2);
    },
  );

  test('accepts a death on the first floor', () async {
    final death = referenceRuns.singleWhere(
      (run) => run.name == 'hunt_to_death',
    );
    final result = await runVerifier(request(seed: 9, record: death.encoded));

    expect(result.errors, isEmpty);
    expect(result.code, 0);
    expect(jsonDecode(result.output), {
      'score': 40,
      'depth': 1,
      'kills': 5,
      'status': 'dead',
      'state_hash': 'FDCF851D',
    });
  });

  test('reports the verified death cell on either floor only when requested', () async {
    final firstFloor = referenceRuns.singleWhere(
      (run) => run.name == 'hunt_to_death',
    );
    const secondFloor =
        '3:00000001:566667666666654444443233322222222222222222133444444444443222222222222222222222222211139567666666666666666668888888';
    for (final (seed, record, floor, x, y, hash) in [
      (9, firstFloor.encoded, 1, 71, 22, 'FDCF851D'),
      (1, secondFloor, 2, 44, 32, '39097932'),
    ]) {
      final input = request(seed: seed, record: record);
      final baseline = await runVerifier(input);
      final extended = await runVerifier(
        input,
        arguments: ['--death-position'],
      );

      expect(baseline.code, 0);
      expect(extended.code, 0);
      expect(extended.errors, isEmpty);
      final verified = jsonDecode(baseline.output) as Map<String, dynamic>;
      expect(verified, containsPair('depth', floor));
      expect(verified, containsPair('state_hash', hash));
      expect(verified, isNot(contains('death_position')));
      expect(jsonDecode(extended.output), {
        ...verified,
        'death_position': {'x': x, 'y': y},
      });
    }
  });

  test('an escape never includes a death cell', () async {
    final baseline = await runVerifier(referenceRequest);
    final extended = await runVerifier(
      referenceRequest,
      arguments: ['--death-position'],
    );

    expect(extended.code, 0);
    expect(extended.output, baseline.output);
  });

  test('accepts exactly 10000 actions', () async {
    final result = await runVerifier(request(record: '$header$actionsAtLimit'));

    expect(result.errors, isEmpty);
    expect(result.code, 0);
    expect(jsonDecode(result.output), {
      'score': 205,
      'depth': 2,
      'kills': 1,
      'status': 'escaped',
      'state_hash': '744C08D0',
    });
  });

  test('accepts exactly 16384 input bytes', () async {
    final result = await runVerifier(requestAtByteLimit);

    expect(result.errors, isEmpty);
    expect(result.code, 0);
    expect(jsonDecode(result.output), containsPair('state_hash', 'DAB6FA8F'));
  });

  final invalidInputs = {
    'different seed': request(seed: 1),
    'negative seed': request(seed: -1),
    'seed above uint32': request(seed: 0x100000000),
    'fractional seed': request(seed: 0.5),
    'unsupported rules': request(rules: 1),
    'non-integer rules': request(rules: 3.0),
    'unversioned record': request(record: record.substring(2)),
    'former record format': request(record: '2:${record.substring(2)}'),
    'unknown command': request(record: '${record}b'),
    'action rejected during replay': request(record: '3:00000000:a'),
    'action after terminal state': request(record: '${record}8'),
    'incomplete run': request(record: record.substring(0, record.length - 1)),
    'record beyond the action limit': request(
      record: '${header}8$actionsAtLimit',
    ),
    'unknown JSON key': request(extra: {'score': 205}),
    'non-string record': utf8.encode('{"seed":0,"rules":3,"record":null}'),
    'non-object JSON': utf8.encode('[]'),
    'multiple JSON values': utf8.encode('${utf8.decode(request())} {}'),
    'malformed UTF-8': [0xff],
    'input beyond the byte limit': [...requestAtByteLimit, 32],
  };

  for (final MapEntry(key: name, value: input) in invalidInputs.entries) {
    test('rejects $name', () async {
      final result = await runVerifier(input);

      expect(result.errors, isEmpty);
      expect(result.code, 2);
      expect(jsonDecode(result.output), {'error': 'invalid_record'});
      expect(const LineSplitter().convert(result.output), hasLength(1));
    });
  }
}
