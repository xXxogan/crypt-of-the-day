import 'dart:async';
import 'dart:convert';
import 'dart:ui' show SemanticsAction;

import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/features/calendar/presentation/calendar_page.dart';
import 'package:crypt_of_the_day/features/result/presentation/pages/replay_page.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _previous = ValueKey('calendar-previous');
const _next = ValueKey('calendar-next');

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

Map<String, Object?> _run(String date, String status, int id) => {
  'date': date,
  'status': 'verified',
  'result': {'id': id, 'date': date, 'score': 15, 'depth': 1, 'kills': 2, 'status': status, 'state_hash': 'ABCD1234'},
};

http.Response _month(
  String month, {
  String today = '2024-02-29',
  String since = '2024-02-02',
  List<Object> days = const [],
}) => _json({'month': month, 'today': today, 'account_since': since, 'days': days});

Future<DailyApi> _open(
  WidgetTester tester,
  DateTime today,
  FutureOr<http.Response> Function(http.Request) respond, {
  Locale locale = const Locale('en'),
}) async {
  final api = DailyApi(
    'https://game.test',
    MockClient((request) async {
      if (request.url.path == '/api/auth/login') {
        final user = (jsonDecode(request.body) as Map<String, dynamic>)['username'];
        return _json({'access_token': 'token-$user', 'account_id': user, 'expires_in': 900});
      }
      return respond(request);
    }),
  );
  addTearDown(api.close);
  await api.login('owner', 'password');
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizationsSetup.delegates,
      supportedLocales: AppLocalizationsSetup.supportedLocales,
      home: CalendarPage(api: api, today: today),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

Finder _cell(String date) => find.byKey(ValueKey('calendar-day-$date'));

String? _status(WidgetTester tester, String date) => tester.widget<Semantics>(_cell(date)).properties.value;

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders leap month states and opens a verified death outside the leaderboard', (tester) async {
    final requests = <String>[];
    await _open(tester, DateTime.utc(2024, 2, 29), (request) {
      requests.add(request.url.path);
      return switch (request.url.path) {
        '/api/history' => _month(
          '2024-02',
          days: [
            _run('2024-02-02', 'escaped', 42),
            {'date': '2024-02-03', 'status': 'open', 'result': null},
            _run('2024-02-04', 'dead', 123),
          ],
        ),
        '/api/runs/123/replay' => _json({'error': 'replay_unavailable'}, 409),
        _ => throw StateError('Unexpected URL ${request.url}'),
      };
    });
    expect(find.text('February 2024'), findsOneWidget);
    expect(_status(tester, '2024-02-01'), isNull);
    expect(_status(tester, '2024-02-02'), 'Escaped');
    expect(_status(tester, '2024-02-03'), 'Unfinished');
    expect(_status(tester, '2024-02-04'), 'Died');
    final semantics = tester.ensureSemantics();
    await tester.pump();
    final accessibleRun = tester.getSemantics(_cell('2024-02-04')).getSemanticsData();
    semantics.dispose();
    expect(accessibleRun.label, 'Sunday, February 4, 2024');
    expect(accessibleRun.value, 'Died');
    expect(accessibleRun.hasAction(SemanticsAction.tap), isTrue);
    expect(_status(tester, '2024-02-05'), 'Missed');
    expect(_status(tester, '2024-02-29'), 'Today');
    expect(_cell('2024-02-30'), findsNothing);
    final escaped = tester.widget<TextButton>(
      find.descendant(of: _cell('2024-02-02'), matching: find.byType(TextButton)),
    );
    final dead = tester.widget<TextButton>(find.descendant(of: _cell('2024-02-04'), matching: find.byType(TextButton)));
    final escapedColor = escaped.style!.foregroundColor!.resolve({});
    final deadColor = dead.style!.foregroundColor!.resolve({});
    expect(escapedColor!.g, greaterThan(escapedColor.r));
    expect(deadColor!.r, greaterThan(deadColor.g));
    expect(find.descendant(of: _cell('2024-02-03'), matching: find.byType(TextButton)), findsNothing);
    expect(tester.widget<IconButton>(find.byKey(_previous)).onPressed, isNull);
    expect(tester.widget<IconButton>(find.byKey(_next)).onPressed, isNull);

    await _tap(tester, _cell('2024-02-04'));
    expect(find.text('Verified score: 15'), findsOneWidget);
    expect(find.text('Sunday, February 4, 2024'), findsOneWidget);
    await _tap(tester, find.text('Watch replay'));
    final replay = tester.widget<ReplayPage>(find.byType(ReplayPage));
    expect(replay.runId, 123);
    expect(replay.date, DateTime.utc(2024, 2, 4));
    expect(requests, ['/api/history', '/api/runs/123/replay']);
  });

  testWidgets('handles new year, future days and a retryable failure in Russian', (tester) async {
    final months = <String?>[];
    await _open(tester, DateTime.utc(2025, 1, 2), (request) {
      final month = request.url.queryParameters['month'];
      months.add(month);
      if (months.length == 1) return _json({'error': 'temporary'}, 503);
      return _month(month!, today: '2025-01-02', since: '2024-12-31');
    }, locale: const Locale('ru'));
    expect(find.text('Не удалось загрузить календарь.'), findsOneWidget);
    await _tap(tester, find.widgetWithText(TextButton, 'Повторить'));
    expect(_status(tester, '2025-01-02'), 'Сегодня');
    expect(_status(tester, '2025-01-03'), isNull);
    await _tap(tester, find.byKey(_previous));
    expect(_status(tester, '2024-12-30'), isNull);
    expect(_status(tester, '2024-12-31'), 'Пропущен');
    expect(tester.widget<IconButton>(find.byKey(_previous)).onPressed, isNull);
    await _tap(tester, find.byKey(_next));
    expect(months, ['2025-01', '2025-01', '2024-12', '2025-01']);
    expect(tester.widget<IconButton>(find.byKey(_next)).onPressed, isNull);
  });

  testWidgets('ignores a delayed response for a month or account that is no longer active', (tester) async {
    var previous = Completer<http.Response>();
    final api = await _open(tester, DateTime.utc(2025, 1, 2), (request) {
      final month = request.url.queryParameters['month']!;
      return month == '2024-12'
          ? previous.future
          : _month(month, today: '2025-01-02', since: '2024-12-01', days: [_run('2025-01-01', 'dead', 99)]);
    });
    await _tap(tester, find.byKey(_previous));
    await _tap(tester, find.byKey(_next));
    previous.complete(
      _month('2024-12', today: '2025-01-02', since: '2024-12-01', days: [_run('2024-12-01', 'dead', 11)]),
    );
    await tester.pumpAndSettle();
    expect(_status(tester, '2025-01-01'), 'Died');
    expect(_cell('2024-12-01'), findsNothing);

    previous = Completer<http.Response>();
    await _tap(tester, find.byKey(_previous));
    await api.login('other', 'password');
    previous.complete(
      _month('2024-12', today: '2025-01-02', since: '2024-12-01', days: [_run('2024-12-01', 'dead', 11)]),
    );
    await tester.pumpAndSettle();
    expect(find.text('Return to the menu and sign in to see your run calendar.'), findsOneWidget);
    expect(_cell('2024-12-01'), findsNothing);
  });
}
