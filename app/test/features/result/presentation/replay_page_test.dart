import 'dart:async';
import 'dart:convert';

import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/features/result/presentation/pages/replay_archive_page.dart';
import 'package:crypt_of_the_day/features/result/presentation/pages/replay_page.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _invalid = 'Этот повтор недоступен или его итог не совпал с результатом сервера.';

http.Response _recording({int id = 1, int rules = 3, String? record, String hash = 'DAB6FA8F'}) => http.Response(
  jsonEncode({
    'run': {
      'id': id,
      'date': '2026-12-01',
      'score': 205,
      'depth': 2,
      'kills': 1,
      'status': 'escaped',
      'state_hash': hash,
    },
    'seed': 0,
    'rules': rules,
    'record': record ?? twoFloorReference.encoded,
  }),
  200,
);

DailyApi _api(FutureOr<http.Response> Function(http.Request) reply, {List<String>? requests}) {
  final api = DailyApi(
    'http://127.0.0.1:8000',
    MockClient((request) async {
      requests?.add('${request.method} ${request.url.path}');
      if (request.url.path == '/api/auth/refresh') {
        return http.Response('{"account_id":"7","access_token":"access","expires_in":900}', 200);
      }
      return reply(request);
    }),
  );
  addTearDown(api.close);
  return api;
}

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('ru'),
  supportedLocales: AppLocalizationsSetup.supportedLocales,
  localizationsDelegates: AppLocalizationsSetup.delegates,
  home: home,
);

ReplayPage _replay(DailyApi api, {int id = 1}) => ReplayPage(api: api, date: DateTime.utc(2026, 12, 1), runId: id);

void main() {
  testWidgets('retries the archive date after a network failure', (tester) async {
    var days = 0;
    final api = _api((request) {
      if (request.url.path == '/api/day') {
        if (++days == 1) return http.Response('{"error":"temporarily_unavailable"}', 503);
        return http.Response('{"date":"2026-12-02","seed":0,"rules":3}', 200);
      }
      expect(request.url.path, '/api/leaderboard');
      expect(request.url.queryParameters['date'], '2026-12-01');
      return http.Response('{"date":"2026-12-01","runs":[]}', 200);
    });
    await tester.pumpWidget(_app(ReplayArchivePage(api: api)));
    await tester.pump();
    await tester.tap(find.text('Повторить загрузку'));
    await tester.pumpAndSettle();
    expect(find.text('Забегов пока нет'), findsOneWidget);
    expect(days, 2);
  });

  testWidgets('plays the verified recording, pauses and resets with no write requests', (tester) async {
    final requests = <String>[];
    final api = _api((_) => _recording(), requests: requests);
    await tester.pumpWidget(_app(_replay(api)));
    await tester.pump();
    expect(find.text('Ход 0 из 118'), findsOneWidget);
    await tester.tap(find.text('Шаг'));
    await tester.pump();
    expect(find.text('Ход 1 из 118'), findsOneWidget);
    await tester.tap(find.text('Воспроизвести'));
    await tester.pump(const Duration(milliseconds: 125));
    await tester.tap(find.text('Пауза'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Ход 2 из 118'), findsOneWidget);
    await tester.tap(find.text('Воспроизвести'));
    await tester.pump(const Duration(seconds: 16));
    expect(find.text('Ход 118 из 118'), findsOneWidget);
    expect(find.text('Подтверждённый счёт: 205'), findsOneWidget);
    await tester.tap(find.text('С начала'));
    await tester.pump();
    expect(find.text('Ход 0 из 118'), findsOneWidget);
    expect(requests, ['POST /api/auth/refresh', 'GET /api/runs/1/replay']);
  });

  testWidgets('retries a failed download at turn zero', (tester) async {
    var downloads = 0;
    final api = _api(
      (_) => ++downloads == 1 ? http.Response('{"error":"temporarily_unavailable"}', 503) : _recording(),
    );
    await tester.pumpWidget(_app(_replay(api)));
    await tester.pump();
    expect(find.text('Не удалось загрузить повтор.'), findsOneWidget);
    await tester.tap(find.text('Повторить загрузку'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Ход 0 из 118'), findsOneWidget);
    expect(downloads, 2);
  });

  for (final (label, response) in [
    ('unsupported rules', _recording(rules: 4)),
    ('corrupt command stream', _recording(record: '3:00000000:8x')),
  ]) {
    testWidgets('shows an error for $label', (tester) async {
      final api = _api((_) => response);
      await tester.pumpWidget(_app(_replay(api)));
      await tester.pump();
      expect(find.text(_invalid), findsOneWidget);
      expect(find.text('Воспроизвести'), findsNothing);
    });
  }

  testWidgets('does not confirm a replay whose final hash differs', (tester) async {
    final api = _api((_) => _recording(hash: '00000000'));
    await tester.pumpWidget(_app(_replay(api)));
    await tester.pump();
    await tester.tap(find.text('Воспроизвести'));
    await tester.pump(const Duration(seconds: 16));
    expect(find.text(_invalid), findsOneWidget);
    expect(find.text('Подтверждённый счёт: 205'), findsNothing);
  });

  testWidgets('ignores a late response from a previous selection', (tester) async {
    final first = Completer<http.Response>();
    final selected = ValueNotifier(1);
    addTearDown(selected.dispose);
    final requests = <String>[];
    final api = _api(
      (request) => request.url.path.endsWith('/1/replay') ? first.future : _recording(id: 2),
      requests: requests,
    );
    await tester.pumpWidget(
      _app(
        ValueListenableBuilder<int>(
          valueListenable: selected,
          builder: (_, id, _) => _replay(api, id: id),
        ),
      ),
    );
    await tester.pump();
    selected.value = 2;
    await tester.pump();
    await tester.pump();
    first.complete(_recording(rules: 4));
    await tester.pump();
    expect(find.text('Ход 0 из 118'), findsOneWidget);
    expect(find.text(_invalid), findsNothing);
    expect(requests, containsAllInOrder(['GET /api/runs/1/replay', 'GET /api/runs/2/replay']));
  });

  testWidgets('closing during a download ignores the late reply', (tester) async {
    final response = Completer<http.Response>();
    final api = _api((_) => response.future);
    await tester.pumpWidget(_app(_replay(api)));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpWidget(_app(const Text('menu')));
    response.complete(_recording());
    await tester.pump();
    expect(find.text('menu'), findsOneWidget);
    expect(find.text('Ход 0 из 118'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing during playback disposes its timer', (tester) async {
    final api = _api((_) => _recording());
    await tester.pumpWidget(_app(_replay(api)));
    await tester.pump();
    await tester.tap(find.text('Воспроизвести'));
    await tester.pump(const Duration(milliseconds: 125));
    expect(find.text('Ход 1 из 118'), findsOneWidget);
    await tester.pumpWidget(_app(const Text('menu')));
    await tester.pump(const Duration(seconds: 16));
    expect(find.text('menu'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
