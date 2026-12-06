import 'dart:convert';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/session_transport.dart';
import 'package:crypt_of_the_day/features/menu/data/repositories/day_error.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _url = 'http://127.0.0.1:8000';
const _entry = <String, Object>{
  'id': 1,
  'date': '2026-11-23',
  'score': 205,
  'depth': 2,
  'kills': 1,
  'status': 'escaped',
  'state_hash': 'DAB6FA8F',
};

void main() {
  test('uses the ordinary HTTP client for registration without starting a session', () async {
    const challenge = 'c0d0bb10-116b-439a-b021-d551c2ed5bfd';
    final requests = <http.Request>[];
    final api = DailyApi(
      _url,
      MockClient((request) async {
        requests.add(request);
        return switch (request.url.path) {
          '/api/auth/policy' => http.Response(
            '{"registration_enabled":true,"policy":{"version":"test-1","url":"https://example.test/privacy"}}',
            200,
          ),
          '/api/auth/register/start' || '/api/auth/register/resend' => http.Response(
            jsonEncode({'challenge_id': challenge, 'expires_in': 900, 'resend_after': 60, 'delivery': 'accepted'}),
            202,
          ),
          '/api/auth/register/confirm' => http.Response('', 204),
          _ => throw StateError('Unexpected URL ${request.url}'),
        };
      }),
      session: MemorySessionTransport(MockClient((_) async => fail('Registration used the cookie transport'))),
    );
    addTearDown(api.close);

    final policy = await api.registrationPolicy();
    expect(policy?.version, 'test-1');
    expect(policy?.url, Uri.parse('https://example.test/privacy'));
    final started = await api.startRegistration('user@example.test', 'some password', policy!.version, consent: true);
    final resend = await api.resendRegistration(started.id);
    await api.confirmRegistration(resend.id, '004237');

    expect(requests.skip(1).map((request) => request.headers['x-crypt-session']), ['1', '1', '1']);
    expect(jsonDecode(requests[1].body), {
      'email': 'user@example.test',
      'password': 'some password',
      'consent': true,
      'policy_version': 'test-1',
    });
    expect(jsonDecode(requests[3].body), {'challenge_id': challenge, 'code': '004237'});
    expect(api.accountId, isNull);
  });

  test('accepts a day, attempt and replay in the current format', () async {
    final date = DateTime.utc(2026, 11, 23);
    final api = DailyApi(
      _url,
      MockClient(
        (request) async => http.Response(switch (request.url.path) {
          '/api/day' => '{"date":"2026-11-23","seed":3,"rules":3}',
          '/api/auth/refresh' => '{"account_id":"7","access_token":"access","expires_in":900}',
          '/api/attempts' =>
            '{"attempt":{"id":"a","date":"2026-11-23","seed":3,"rules":3,"status":"open","result":null}}',
          '/api/runs/1/replay' => jsonEncode({'run': _entry, 'seed': 3, 'rules': 3, 'record': '3:00000003:8'}),
          _ => throw StateError('Unexpected URL ${request.url}'),
        }, 200),
      ),
    );
    addTearDown(api.close);
    final day = await api.getToday();
    expect(day.seed, 3);
    expect((await api.findAttempt(date))?.seed, 3);
    expect((await api.replay(date, 1)).record.encode(), '3:00000003:8');
  });

  test('loads the authorized replay and checks the requested metadata and record', () async {
    final date = DateTime.utc(2026, 11, 23);
    final response = <String, Object>{'run': _entry, 'seed': 0, 'rules': 3, 'record': twoFloorReference.encoded};
    final api = DailyApi(
      _url,
      MockClient((request) async {
        if (request.url.path == '/api/auth/refresh') {
          return http.Response('{"account_id":"7","access_token":"access","expires_in":900}', 200);
        }
        expect(request.method, 'GET');
        expect(request.url.path, startsWith('/api/runs/'));
        expect(request.url.path, endsWith('/replay'));
        expect(request.headers['authorization'], 'Bearer access');
        return http.Response(jsonEncode(response), 200);
      }),
    );
    addTearDown(api.close);
    final replay = await api.replay(date, 1);
    expect(replay.run.stateHash, 'DAB6FA8F');
    expect(replay.record.encode(), twoFloorReference.encoded);
    await expectLater(api.replay(date, 2), throwsA(isA<DailyApiError>()));
    response['seed'] = 1;
    await expectLater(api.replay(date, 1), throwsA(isA<DailyApiError>()));
  });

  test('reads and publishes a dated grave over authenticated routes', () async {
    final date = DateTime.utc(2026, 11, 23);
    final grave = {'id': 42, 'date': '2026-11-23', 'floor': 2, 'x': 44, 'y': 32, 'message': '🕯️'};
    final requests = <String>[];
    final api = DailyApi(
      _url,
      MockClient((request) async {
        requests.add('${request.method} ${request.url.path}');
        if (request.url.path == '/api/auth/refresh') {
          return http.Response('{"account_id":"7","access_token":"access","expires_in":900}', 200);
        }
        expect(request.headers['authorization'], 'Bearer access');
        if (request.url.path == '/api/graves') {
          expect(request.url.queryParameters, {'date': '2026-11-23', 'floor': '2'});
          return http.Response(
            jsonEncode({
              'date': '2026-11-23',
              'floor': 2,
              'graves': [
                grave,
                {...grave, 'id': 43, 'message': 'Legacy epitaph'},
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(request.url.path, '/api/runs/8/grave');
        if (request.method == 'GET') return http.Response('{"can_publish":true,"grave":null}', 200);
        expect(jsonDecode(request.body), {'message': '🕯️'});
        return http.Response(jsonEncode(grave), 201, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    addTearDown(api.close);

    await expectLater(api.publishGrave(date, 2, 8, 'arbitrary text'), throwsA(isA<DailyApiError>()));
    final status = await api.graveStatus(date, 2, 8);
    final posted = await api.publishGrave(date, 2, 8, '🕯️');
    final read = (await api.graves(date, 2)).single;

    expect(status.canPublish, isTrue);
    expect(status.grave, isNull);
    expect(posted.id, read.id);
    expect(read.pos, const Pos(44, 32));
    expect(read.message, '🕯️');
    expect(requests, ['POST /api/auth/refresh', 'GET /api/runs/8/grave', 'POST /api/runs/8/grave', 'GET /api/graves']);
  });

  test('restores a session and refreshes one time before resubmitting the same attempt', () async {
    final seen = <String>[];
    var refreshes = 0;
    final api = DailyApi(
      _url,
      MockClient((request) async {
        seen.add(request.url.path);
        if (request.url.path == '/api/auth/refresh') {
          expect(request.headers['x-crypt-session'], '1');
          expect(jsonDecode(request.body)['refresh_id'], isA<String>());
          return http.Response(
            jsonEncode({'account_id': '7', 'access_token': 'access-${++refreshes}', 'expires_in': 900}),
            200,
          );
        }
        expect(jsonDecode(request.body), {'attempt_id': 'attempt-8', 'record': '3:0000002a:98a'});
        if (request.headers['authorization'] == 'Bearer access-1') {
          return http.Response('{"error":"authentication_required"}', 401);
        }
        expect(request.headers['authorization'], 'Bearer access-2');
        return http.Response(jsonEncode(_entry), 201);
      }),
    );
    addTearDown(api.close);

    expect(await api.restoreSession(), '7');
    final run = await api.submit(DateTime.utc(2026, 11, 23), '3:0000002a:98a', attemptId: 'attempt-8');

    expect(run.id, 1);
    expect(seen, ['/api/auth/refresh', '/api/runs', '/api/auth/refresh', '/api/runs']);
  });

  test('loads a dungeon with its server date at midnight UTC', () async {
    final api = DailyApi(
      _url,
      MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.toString(), '$_url/api/day');
        return http.Response('{"date":"2026-11-23","seed":4294967295,"rules":3}', 200);
      }),
    );
    addTearDown(api.close);

    final day = await api.getToday();

    expect(day.date, DateTime.utc(2026, 11, 23));
    expect(day.seed, 0xFFFFFFFF);
  });

  for (final payload in [
    '{"date":"2026-02-31","seed":42,"rules":3}',
    '{"date":"2026-11-23","seed":4294967296,"rules":3}',
    '{"date":"2026-11-23","seed":42,"rules":1}',
  ]) {
    test('treats invalid daily dungeon data as unavailable: $payload', () async {
      final api = DailyApi(_url, MockClient((_) async => http.Response(payload, 200)));
      addTearDown(api.close);

      await expectLater(api.getToday(), throwsA(isA<DayUnavailableError>()));
    });
  }

  for (final status in [200, 201]) {
    test('submits only the run date and encoded actions and accepts HTTP $status', () async {
      final api = DailyApi(
        _url,
        MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.toString(), '$_url/api/runs');
          expect(request.headers['content-type'], 'application/json');
          expect(jsonDecode(request.body), {'date': '2026-11-23', 'record': '3:0000002a:98a'});
          return http.Response(jsonEncode(_entry), status);
        }),
      );
      addTearDown(api.close);

      final run = await api.submit(DateTime.utc(2026, 11, 23), '3:0000002a:98a');

      expect(run.id, 1);
      expect(run.score, 205);
      expect(run.depth, 2);
      expect(run.kills, 1);
      expect(run.status, RunStatus.escaped);
      expect(run.stateHash, 'DAB6FA8F');
    });
  }

  test('loads the leaderboard for the submitted date in server order', () async {
    final api = DailyApi(
      '$_url/',
      MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.toString(), '$_url/api/leaderboard?date=2026-11-23');
        return http.Response(
          jsonEncode({
            'date': '2026-11-23',
            'runs': [
              {..._entry, 'id': 7, 'score': 220},
              _entry,
            ],
          }),
          200,
        );
      }),
    );
    addTearDown(api.close);

    final runs = await api.leaderboard(DateTime.utc(2026, 11, 23));

    expect(runs.map((run) => run.id), [7, 1]);
  });
}
