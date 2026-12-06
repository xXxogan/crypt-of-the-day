import 'dart:async';
import 'dart:convert';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/app/di/injection.dart';
import 'package:crypt_of_the_day/app/router/app_router.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/local_attempts.dart';
import 'package:crypt_of_the_day/features/game/game.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_cubit.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_view.dart';
import 'package:crypt_of_the_day/features/menu/data/models/day_seed.dart';
import 'package:crypt_of_the_day/features/menu/data/repositories/day_error.dart';
import 'package:crypt_of_the_day/features/menu/data/repositories/day_repository.dart';
import 'package:crypt_of_the_day/features/menu/presentation/cubit/menu_cubit.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _RetryRepository implements DayRepository {
  _RetryRepository(this.nextDay);

  final Future<DaySeed> nextDay;
  bool _failed = false;

  @override
  Future<DaySeed> getToday() async {
    if (_failed) return nextDay;
    _failed = true;
    throw const DayUnavailableError();
  }
}

Future<void> _openMenu(WidgetTester tester, Locale locale) async {
  final router = getIt<AppRouter>();
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router.config(),
      locale: locale,
      localizationsDelegates: AppLocalizationsSetup.delegates,
      supportedLocales: AppLocalizationsSetup.supportedLocales,
    ),
  );
  // The home route initializes its nested navigator after the first frame.
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

const _owner = 'account';
const _old = '2026-11-24';
const _today = '2026-11-25';
const _tomorrow = '2026-11-26';

Map<String, Object?> _openAttempt(String date) => {
  'id': 'attempt-$date',
  'date': date,
  'seed': 0,
  'rules': 3,
  'status': 'open',
  'result': null,
};

http.Response _json(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status, headers: {'content-type': 'application/json; charset=utf-8'});

Future<LocalAttempts> _networkMenu(
  FutureOr<http.Response> Function(http.Request request) handle, {
  http.Response Function()? refresh,
  String Function()? currentDate,
  bool verifiedEmail = false,
}) async {
  await getIt.reset();
  configureDependencies(
    apiUrl: 'http://127.0.0.1:8000',
    client: MockClient((request) async {
      if (request.url.path == '/api/day') {
        return _json({'date': currentDate?.call() ?? _today, 'seed': 0, 'rules': 3});
      }
      if (request.url.path == '/api/auth/refresh') {
        return refresh?.call() ?? _json({'access_token': 'token', 'account_id': _owner, 'expires_in': 900});
      }
      if (request.url.path == '/api/auth/account') {
        expect(request.headers['authorization'], 'Bearer token');
        return _json({
          'email_verified': verifiedEmail,
          'email_hint': verifiedEmail ? '***@example.test' : null,
          'password_change_enabled': verifiedEmail,
        });
      }
      if (request.url.path == '/api/graves') {
        expect(request.method, 'GET');
        expect(request.headers['authorization'], 'Bearer token');
        final query = request.url.queryParameters;
        return _json({'date': query['date'], 'floor': int.parse(query['floor']!), 'graves': []});
      }
      return handle(request);
    }),
  );
  final local = LocalAttempts(getIt<DailyApi>().serverKey, storage: MemoryAttemptStorage());
  await getIt.unregister<LocalAttempts>();
  getIt.registerSingleton(local);
  return local;
}

void main() {
  setUp(configureDependencies);
  tearDown(() => getIt.reset());

  testWidgets('deletes the signed-in account after password confirmation and clears local attempts', (tester) async {
    var deletionRequests = 0;
    final date = DateTime.parse('${_old}T00:00:00Z');
    final local = await _networkMenu((request) {
      if (request.url.path == '/api/attempts') return _json({'attempt': null});
      expect(request.url.path, '/api/auth/account/delete');
      expect(request.headers['authorization'], 'Bearer token');
      expect(jsonDecode(request.body), {'password': 'current-password'});
      return ++deletionRequests == 1 ? _json({'error': 'invalid_password'}, 403) : http.Response('', 204);
    });
    await local.intent(_owner, date);
    await local.intent('another-account', date);
    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('account-delete-open'));
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(deletionRequests, 0);
    await tester.enterText(find.byKey(const ValueKey('account-delete-password')), 'current-password');
    final confirm = find.byKey(const ValueKey('account-delete-confirm'));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('Check your password and try again.'), findsOneWidget);
    expect(await local.intent(_owner, date, create: false), isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(getIt<DailyApi>().accountId, isNull);
    expect(find.byKey(const ValueKey('auth-username')), findsOneWidget);
    expect(await local.intent(_owner, date, create: false), isNull);
    expect(await local.intent('another-account', date, create: false), isNotNull);
  });

  testWidgets('opens the current UTC month from the signed-in menu', (tester) async {
    final months = <String?>[];
    await _networkMenu((request) {
      if (request.url.path == '/api/attempts') return _json({'attempt': null});
      expect(request.url.path, '/api/history');
      expect(request.headers['authorization'], 'Bearer token');
      months.add(request.url.queryParameters['month']);
      return _json({'month': '2026-11', 'today': _today, 'account_since': _old, 'days': []});
    });

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    final calendar = find.byKey(const ValueKey('calendar-open'));
    await tester.ensureVisible(calendar);
    await tester.tap(calendar);
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
    expect(months, ['2026-11']);
  });

  for (final lostResponse in [false, true]) {
    testWidgets('keeps the saved run after password change with lost response=$lostResponse', (tester) async {
      final requests = <http.Request>[];
      final local = await _networkMenu((request) {
        requests.add(request);
        return switch (request.url.path) {
          '/api/attempts' => _json({'attempt': _openAttempt(_today)}),
          '/api/auth/password/start' => _json({
            'challenge_id': 'change-id',
            'expires_in': 900,
            'resend_after': 60,
            'delivery': 'accepted',
          }, 202),
          '/api/auth/password/confirm' =>
            lostResponse ? throw http.ClientException('Confirmation response lost') : http.Response('', 204),
          '/api/auth/logout' => http.Response('', 204),
          '/api/auth/login' => _json({'access_token': 'token', 'account_id': _owner, 'expires_in': 900}),
          _ => throw StateError('Unexpected URL ${request.url}'),
        };
      }, verifiedEmail: true);
      final date = DateTime.parse('${_today}T00:00:00Z');
      final remote = DailyAttempt('attempt-$_today', date, 0);
      final saved = await local.open(_owner, remote, startKey: await local.intent(_owner, date));
      final game = saved.restore().session..apply(const Wait());
      await saved.save(game);

      await _openMenu(tester, const Locale('en'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Change password'));
      await tester.pumpAndSettle();
      expect(find.textContaining('***@example.test'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('password-change-send')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('password-change-code')), '004237');
      await tester.enterText(find.byKey(const ValueKey('password-change-new')), 'new-password');
      final confirm = find.byKey(const ValueKey('password-change-confirm'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      final sent = requests.singleWhere((request) => request.url.path.endsWith('/password/confirm'));
      expect(sent.headers['authorization'], 'Bearer token');
      expect(jsonDecode(sent.body), {'challenge_id': 'change-id', 'code': '004237', 'new_password': 'new-password'});
      if (lostResponse) {
        expect(find.textContaining('If the change went through'), findsOneWidget);
        final signOut = find.text('Sign out');
        await tester.ensureVisible(signOut);
        await tester.tap(signOut);
        await tester.pumpAndSettle();
      }
      expect(getIt<DailyApi>().accountId, isNull);
      await tester.enterText(find.byKey(const ValueKey('auth-username')), 'player@example.test');
      await tester.enterText(find.byKey(const ValueKey('auth-password')), 'new-password');
      await tester.tap(find.text('Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('Continue run'), findsOneWidget);
      expect((await local.open(_owner, remote)).restore().session.stateHash(), game.stateHash());
    });
  }

  testWidgets('continues a saved past run and leaves the new day free', (tester) async {
    final lookedUpDates = <String?>[];
    final local = await _networkMenu((request) {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/attempts');
      final date = request.url.queryParameters['date'];
      lookedUpDates.add(date);
      return _json({'attempt': date == _old ? _openAttempt(_old) : null});
    });
    final date = DateTime.parse('${_old}T00:00:00Z');
    final active = await local.open(
      _owner,
      DailyAttempt('attempt-$_old', date, 0),
      startKey: await local.intent(_owner, date),
    );
    final game = active.restore().session..apply(const Wait());
    await active.save(game);
    await local.intent('different-account', DateTime.utc(2026, 11, 23));

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();

    expect(find.text('Start run'), findsOneWidget);
    expect(find.text('Change password'), findsNothing);
    expect(find.text('Continue run for 11/23/2026'), findsNothing);
    await tester.tap(find.text('Continue run for 11/24/2026'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final page = tester.widget<GamePage>(find.byType(GamePage));
    expect(page.dayDate, date);
    expect(page.attempt!.restore().session.stateHash(), game.stateHash());
    expect(lookedUpDates, [_today, _old]);
  });

  testWidgets('reuses the start key for a lost response and removes only an unissued old intention', (tester) async {
    final starts = <Map<String, dynamic>>[];
    final local = await _networkMenu((request) {
      expect(request.url.path, '/api/attempts');
      if (request.method == 'GET') {
        final date = request.url.queryParameters['date'];
        return _json({'attempt': date == _old ? _openAttempt(_old) : null});
      }
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      starts.add(body);
      if (body['date'] == _old) return _json({'attempt': _openAttempt(_old), 'can_initialize': true});
      expect(body['date'], '2026-11-23');
      return _json({'error': 'day_changed'}, 409);
    });
    final expiredDate = DateTime.utc(2026, 11, 23);
    final previousDate = DateTime.parse('${_old}T00:00:00Z');
    final expiredKey = await local.intent(_owner, expiredDate);
    final previousKey = await local.intent(_owner, previousDate);

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue run for 11/23/2026'));
    await tester.pumpAndSettle();
    expect(find.text('No attempt was started for that day.'), findsOneWidget);
    expect(find.text('Continue run for 11/23/2026'), findsNothing);
    expect(await local.intent(_owner, expiredDate, create: false), isNull);
    expect(find.text('Start run'), findsOneWidget);

    await tester.tap(find.text('Continue run for 11/24/2026'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.widget<GamePage>(find.byType(GamePage)).dayDate, previousDate);
    expect(starts, [
      {'date': '2026-11-23', 'start_key': expiredKey},
      {'date': _old, 'start_key': previousKey},
    ]);
  });

  testWidgets('submits a pending past result with its original attempt id', (tester) async {
    const hash = 'DAB6FA8F';
    final result = {
      'id': 17,
      'date': _old,
      'score': 205,
      'depth': 2,
      'kills': 0,
      'status': 'escaped',
      'state_hash': hash,
    };
    Map<String, dynamic>? submission;
    final local = await _networkMenu((request) {
      switch (request.url.path) {
        case '/api/attempts':
          final date = request.url.queryParameters['date'];
          return _json({'attempt': date == _old ? _openAttempt(_old) : null});
        case '/api/runs':
          submission = jsonDecode(request.body) as Map<String, dynamic>;
          return _json(result, 201);
        case '/api/leaderboard':
          expect(request.url.queryParameters['date'], _old);
          return _json({
            'date': _old,
            'runs': [result],
          });
      }
      fail('Unexpected request ${request.url}');
    });
    final date = DateTime.parse('${_old}T00:00:00Z');
    final active = await local.open(
      _owner,
      DailyAttempt('attempt-$_old', date, 0),
      startKey: await local.intent(_owner, date),
    );
    final fixture = twoFloorReference.record;
    final game = active.restore().session;
    for (final action in fixture.actions) {
      game.apply(action);
      await active.save(game);
    }

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue run for 11/24/2026'));
    await tester.pumpAndSettle();

    expect(find.text('Verified score: 205'), findsOneWidget);
    expect(submission, {'attempt_id': 'attempt-$_old', 'record': fixture.encode()});
  });

  testWidgets('shows the already verified result for a saved past attempt', (tester) async {
    final local = await _networkMenu((request) {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/attempts');
      final date = request.url.queryParameters['date'];
      return _json({
        'attempt': date == _old
            ? {
                ..._openAttempt(_old),
                'status': 'verified',
                'result': {
                  'id': 17,
                  'date': _old,
                  'score': 205,
                  'depth': 2,
                  'kills': 1,
                  'status': 'escaped',
                  'state_hash': 'DAB6FA8F',
                },
              }
            : null,
      });
    });
    final date = DateTime.parse('${_old}T00:00:00Z');
    await local.open(_owner, DailyAttempt('attempt-$_old', date, 0), startKey: await local.intent(_owner, date));

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue run for 11/24/2026'));
    await tester.pumpAndSettle();

    expect(find.text('Verified score for 11/24/2026: 205'), findsOneWidget);
    expect(find.text('Start run'), findsOneWidget);
    expect(find.byType(GamePage), findsNothing);
  });

  testWidgets('offers sign-in without clearing the saved result when the session expires', (tester) async {
    var submissions = 0;
    final local = await _networkMenu(
      (request) {
        if (request.url.path == '/api/attempts') {
          final date = request.url.queryParameters['date'];
          return _json({'attempt': date == _old ? _openAttempt(_old) : null});
        }
        expect(request.url.path, '/api/runs');
        submissions++;
        return _json({'error': 'authentication_required'}, 401);
      },
      refresh: () => submissions == 0
          ? _json({'access_token': 'token', 'account_id': _owner, 'expires_in': 900})
          : _json({'error': 'session_expired'}, 401),
    );
    final date = DateTime.parse('${_old}T00:00:00Z');
    final remote = DailyAttempt('attempt-$_old', date, 0);
    final active = await local.open(_owner, remote, startKey: await local.intent(_owner, date));
    final game = active.restore().session;
    for (final action in twoFloorReference.record.actions) {
      game.apply(action);
      await active.save(game);
    }

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue run for 11/24/2026'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('auth-username')),
      findsOneWidget,
      reason: tester.widgetList<Text>(find.byType(Text)).map((widget) => widget.data).join(' | '),
    );
    expect((await local.open(_owner, remote)).restore().session.stateHash(), game.stateHash());
    expect(submissions, 1);
  });

  for (final rollover in [false, true]) {
    testWidgets('refreshes the menu after a verified death with rollover=$rollover', (tester) async {
      final death = referenceRuns.singleWhere((run) => run.expectedStatus == RunStatus.dead);
      final record = death.record;
      final date = DateTime.parse('${_today}T00:00:00Z');
      final result = {
        'id': 42,
        'date': _today,
        'score': 40,
        'depth': 1,
        'kills': 5,
        'status': 'dead',
        'state_hash': 'FDCF851D',
      };
      var verified = false;
      final local = await _networkMenu((request) {
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/attempts'):
            if (request.url.queryParameters['date'] == _tomorrow) return _json({'attempt': null});
            return _json({
              'attempt': {
                ..._openAttempt(_today),
                'seed': record.daySeed,
                if (verified) ...{'status': 'verified', 'result': result},
              },
            });
          case ('POST', '/api/runs'):
            verified = true;
            return _json(result, 201);
          case ('GET', '/api/leaderboard'):
            return _json({
              'date': _today,
              'runs': [result],
            });
          case ('GET', '/api/runs/42/grave'):
            return _json({'can_publish': true, 'grave': null});
        }
        fail('Unexpected request ${request.url}');
      }, currentDate: () => rollover && verified ? _tomorrow : _today);
      final remote = DailyAttempt('attempt-$_today', date, record.daySeed);
      final active = await local.open(_owner, remote, startKey: await local.intent(_owner, date));
      final game = active.restore().session;
      for (final action in record.actions.take(record.actions.length - 1)) {
        game.apply(action);
        await active.save(game);
      }

      await _openMenu(tester, const Locale('en'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue run'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      tester.element(find.byType(GameView)).read<GameCubit>().act(record.actions.last);
      await tester.pumpAndSettle();
      expect(find.text('Leave reaction'), findsOneWidget);

      await tester.tap(find.text('Back to menu'));
      await tester.pumpAndSettle();

      expect(find.text('Loading…'), findsNothing);
      if (rollover) {
        expect(find.text('Start run'), findsOneWidget);
        expect(find.text('Verified score: 40'), findsNothing);
      } else {
        expect(find.text('Verified score: 40'), findsOneWidget);
        expect(tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Grave')).onPressed, isNotNull);
      }
    });
  }

  testWidgets('refreshes a visible menu at the UTC day boundary', (tester) async {
    var currentDate = _today;
    await _networkMenu((request) {
      expect(request.url.path, '/api/attempts');
      return _json({
        'attempt': request.url.queryParameters['date'] == _today
            ? {
                ..._openAttempt(_today),
                'status': 'verified',
                'result': {
                  'id': 42,
                  'date': _today,
                  'score': 40,
                  'depth': 1,
                  'kills': 5,
                  'status': 'dead',
                  'state_hash': 'FDCF851D',
                },
              }
            : null,
      });
    }, currentDate: () => currentDate);
    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    expect(find.text('Verified score: 40'), findsOneWidget);

    currentDate = _tomorrow;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();

    expect(find.text('Start run'), findsOneWidget);
    expect(find.text('Verified score: 40'), findsNothing);
  });

  testWidgets('opens a past verified run outside the leaderboard without local data', (tester) async {
    final lookedUpDates = <String?>[];
    final death = referenceRuns.singleWhere((run) => run.expectedStatus == RunStatus.dead);
    final result = {
      'id': 42,
      'date': _old,
      'score': 40,
      'depth': 1,
      'kills': 5,
      'status': 'dead',
      'state_hash': 'FDCF851D',
    };
    final local = await _networkMenu((request) {
      switch (request.url.path) {
        case '/api/attempts':
          expect(request.headers['authorization'], 'Bearer token');
          final date = request.url.queryParameters['date'];
          lookedUpDates.add(date);
          return _json({
            'attempt': date == _old
                ? {..._openAttempt(_old), 'seed': death.record.daySeed, 'status': 'verified', 'result': result}
                : null,
          });
        case '/api/leaderboard':
          return _json({'error': 'temporarily_unavailable'}, 503);
        case '/api/runs/42/grave':
          return _json({'can_publish': true, 'grave': null});
        case '/api/runs/42/replay':
          expect(request.headers['authorization'], 'Bearer token');
          return _json({'run': result, 'seed': death.record.daySeed, 'rules': 3, 'record': death.encoded});
        default:
          fail('Unexpected request ${request.url}');
      }
    });
    expect(await local.previousDates(_owner, DateTime.utc(2026, 11, 25)), isEmpty);

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Past leaderboards'));
    await tester.pumpAndSettle();

    expect(lookedUpDates, [_today, _old]);
    expect(find.text('Verified score for 11/24/2026: 40'), findsOneWidget);
    expect(find.text('Watch replay'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Grave'));
    await tester.pumpAndSettle();
    expect(find.text('Leave reaction'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watch replay'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Turn 0 of ${death.record.actions.length}'), findsOneWidget);
  });

  testWidgets('reopens reaction for an already confirmed death from the menu', (tester) async {
    await _networkMenu((request) {
      expect(request.method, 'GET');
      if (request.url.path == '/api/attempts') {
        return _json({
          'attempt': {
            ..._openAttempt(_today),
            'status': 'verified',
            'result': {
              'id': 42,
              'date': _today,
              'score': 40,
              'depth': 1,
              'kills': 5,
              'status': 'dead',
              'state_hash': 'FDCF851D',
            },
          },
        });
      }
      expect(request.url.path, '/api/runs/42/grave');
      return _json({'can_publish': true, 'grave': null});
    });

    await _openMenu(tester, const Locale('en'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Grave'));
    await tester.pumpAndSettle();

    expect(find.text('Leave reaction'), findsOneWidget);
  });

  testWidgets('shows loading and starts the daily run after the seed is available', (tester) async {
    await _openMenu(tester, const Locale('ru'));
    final configuredDay = getIt<DayRepository>().getToday();

    expect(find.text('Загрузка…'), findsOneWidget);
    expect(find.text('Начать забег'), findsNothing);
    await tester.pump(const Duration(milliseconds: 299));
    expect(find.text('Загрузка…'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1));
    final day = await configuredDay;
    final displayedSeed = find.textContaining(RegExp(r'^Seed 0x[0-9A-F]{8}$'));
    expect(displayedSeed, findsOneWidget);
    final seedText = tester.widget<Text>(displayedSeed).data!;
    expect(int.parse(seedText.substring('Seed 0x'.length), radix: 16), day.seed);
    expect(find.textContaining('Подземелье '), findsOneWidget);
    expect(getIt.maybeGet<DailyApi>(), isNull);
    expect(find.text('Таблица прошлых дней'), findsNothing);
    await tester.tap(find.text('Начать забег'));
    await tester.pump();

    expect(tester.widget<GamePage>(find.byType(GamePage)).daySeed, day.seed);
  });

  testWidgets('retries an unavailable day and passes the repository seed to the game', (tester) async {
    final day = Completer<DaySeed>();
    await getIt.unregister<DayRepository>();
    getIt.registerSingleton<DayRepository>(_RetryRepository(day.future));
    await _openMenu(tester, const Locale('en'));

    expect(find.text('Could not load today’s dungeon'), findsOneWidget);
    expect(find.text('Start run'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Loading…'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);

    day.complete(DaySeed(date: DateTime.utc(2026, 11, 3), seed: 0xAA));
    await tester.pump();
    expect(find.text('Dungeon for 11/3/2026'), findsOneWidget);
    expect(find.text('Seed 0x000000AA'), findsOneWidget);
    await tester.tap(find.text('Start run'));
    await tester.pump();

    expect(tester.widget<GamePage>(find.byType(GamePage)).daySeed, 0xAA);
  });

  testWidgets('a configured server failure keeps the dungeon unavailable until retry', (tester) async {
    var requests = 0;
    await getIt.reset();
    configureDependencies(
      apiUrl: 'http://127.0.0.1:8000',
      client: MockClient((request) async {
        if (request.url.path == '/api/auth/refresh') return http.Response('{"error":"session_expired"}', 401);
        expect(request.url.path, '/api/day');
        requests++;
        return requests == 1
            ? http.Response('', 503)
            : http.Response('{"date":"2026-11-23","seed":170,"rules":3}', 200);
      }),
    );
    await _openMenu(tester, const Locale('ru'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось получить подземелье дня'), findsOneWidget);
    expect(find.text('Начать забег'), findsNothing);

    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();

    expect(requests, 2);
    expect(find.text('Seed 0x000000AA'), findsOneWidget);
    expect(find.text('Войти'), findsOneWidget);
    expect(find.text('Начать забег'), findsNothing);
  });

  testWidgets('the reference check replays the runs and keeps the daily run available', (tester) async {
    await _openMenu(tester, const Locale('ru'));

    final replay = find.text('Переиграть эталонный забег');
    expect(replay, findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    if (!kDebugMode) {
      expect(replay, findsNothing);
      final title = find.text('Склеп дня');
      for (var tap = 0; tap < 4; tap++) {
        await tester.tap(title);
      }
      await tester.pump();
      expect(replay, findsNothing);
      await tester.tap(title);
      await tester.pump();
    }
    expect(replay, findsOneWidget);
    await tester.tap(replay);
    await tester.pump();

    expect(find.text('Эталон: OK (623F3958)'), findsOneWidget);
    expect(find.text('Начать забег'), findsOneWidget);
  });

  testWidgets('a rejected reference action replaces the previous OK and allows another check', (tester) async {
    await _openMenu(tester, const Locale('ru'));
    await tester.pump(const Duration(milliseconds: 300));
    final start = find.text('Начать забег');
    final cubit = tester.element(start).read<MenuCubit>();
    final ok = find.text('Эталон: OK (623F3958)');
    cubit.checkReferenceRun();
    await tester.pump();
    expect(ok, findsOneWidget);

    cubit.checkReferenceRun(
      runs: const [
        ReferenceRun(name: 'escape', encoded: '00000001:9', expectedHash: 0, expectedStatus: RunStatus.escaped),
      ],
    );
    await tester.pump();

    expect(ok, findsNothing);
    expect(find.text('Не удалось переиграть эталонный забег escape'), findsOneWidget);
    expect(start, findsOneWidget);
    await tester.tap(find.text('Переиграть эталонный забег'));
    await tester.pumpAndSettle();
    expect(ok, findsOneWidget);
  });
}
