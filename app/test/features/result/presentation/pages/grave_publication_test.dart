import 'dart:convert';

import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/local_attempts.dart';
import 'package:crypt_of_the_day/features/result/presentation/widgets/grave_publication.dart';
import 'package:crypt_of_the_day/features/result/presentation/widgets/run_verification.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('explains why a confirmed death without server coordinates cannot publish', (tester) async {
    final api = DailyApi(
      'http://127.0.0.1:8000',
      MockClient((request) async {
        if (request.url.path == '/api/auth/refresh') {
          return http.Response('{"account_id":"7","access_token":"access","expires_in":900}', 200);
        }
        expect(request.url.path, '/api/runs/5/grave');
        return http.Response('{"can_publish":false,"grave":null}', 200);
      }),
    );
    addTearDown(api.close);
    await api.restoreSession();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizationsSetup.delegates,
        supportedLocales: AppLocalizationsSetup.supportedLocales,
        home: Scaffold(
          body: GravePublication(api: api, date: DateTime.utc(2026, 12, 1), floor: 1, runId: 5),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('The server has no verified place of death for this run.'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('keeps the reaction on failure and publishes it for the confirmed run', (tester) async {
    final date = DateTime.utc(2026, 12, 1);
    final record = referenceRuns.singleWhere((run) => run.name == 'hunt_to_death').record;
    final posted = <Object?>[];
    final api = DailyApi(
      'http://127.0.0.1:8000',
      MockClient((request) async {
        switch ((request.method, request.url.path)) {
          case ('POST', '/api/auth/refresh'):
            return http.Response('{"account_id":"7","access_token":"access","expires_in":900}', 200);
          case ('POST', '/api/runs'):
            return http.Response(
              '{"id":5,"date":"2026-12-01","score":40,"depth":1,"kills":5,"status":"dead","state_hash":"FDCF851D"}',
              201,
            );
          case ('GET', '/api/leaderboard'):
            return http.Response('{"date":"2026-12-01","runs":[]}', 200);
          case ('GET', '/api/runs/5/grave'):
            return http.Response('{"can_publish":true,"grave":null}', 200);
          case ('POST', '/api/runs/5/grave'):
            posted.add(jsonDecode(request.body));
            if (posted.length == 1) return http.Response('{"error":"temporarily_unavailable"}', 503);
            return http.Response(
              '{"id":2,"date":"2026-12-01","floor":1,"x":71,"y":22,"message":"🕯️"}',
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          default:
            fail('Unexpected request: $request');
        }
      }),
    );
    addTearDown(api.close);
    await api.restoreSession();
    final local = LocalAttempts(api.serverKey, storage: MemoryAttemptStorage());
    final startKey = await local.intent('7', date);
    final attempt = await local.open('7', DailyAttempt('a', date, record.daySeed), startKey: startKey);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizationsSetup.delegates,
        supportedLocales: AppLocalizationsSetup.supportedLocales,
        home: Scaffold(
          body: RunVerification(api: api, date: date, record: record, attempt: attempt, onSignIn: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    final choice = find.byKey(const ValueKey('grave-reaction-🕯️'));
    await tester.tap(choice);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Leave reaction'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(choice).selected, isTrue);
    await tester.tap(find.text('Leave reaction'));
    await tester.pumpAndSettle();
    expect(find.text('🕯️'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(posted, List.filled(2, {'message': '🕯️'}));
  });
}
