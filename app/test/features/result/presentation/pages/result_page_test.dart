import 'dart:async';
import 'dart:convert';

import 'package:auto_route/auto_route.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/app/di/injection.dart';
import 'package:crypt_of_the_day/app/router/app_router.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/local_attempts.dart';
import 'package:crypt_of_the_day/features/game/game.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_cubit.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_state.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_view.dart';
import 'package:crypt_of_the_day/features/menu/data/models/day_seed.dart';
import 'package:crypt_of_the_day/features/menu/data/repositories/day_repository.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:talker/talker.dart';

class _DayRepository implements DayRepository {
  const _DayRepository(this.seed);

  final int seed;

  @override
  Future<DaySeed> getToday() async => DaySeed(date: DateTime.utc(2026, 11, 21), seed: seed);
}

Future<void> _openApp(WidgetTester tester, int seed, {String? path}) async {
  await getIt.unregister<DayRepository>();
  getIt.registerSingleton<DayRepository>(_DayRepository(seed));
  await _pumpApp(tester, path: path);
}

Future<void> _pumpApp(WidgetTester tester, {String? path, Locale locale = const Locale('ru')}) async {
  final router = getIt<AppRouter>();
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router.config(deepLinkBuilder: path == null ? null : (_) => DeepLink.path(path)),
      locale: locale,
      localizationsDelegates: AppLocalizationsSetup.delegates,
      supportedLocales: AppLocalizationsSetup.supportedLocales,
    ),
  );
  await tester.pumpAndSettle();
}

Future<GameCubit> _startRun(WidgetTester tester, int seed) async {
  await _openApp(tester, seed);
  await tester.tap(find.text('Начать забег'));
  await _advanceTransition(tester);
  return tester.element(find.byType(GameView)).read<GameCubit>();
}

Future<void> _advanceTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Iterable<String> _routeNames() =>
    getIt<AppRouter>().innerRouterOf<StackRouter>(HomeRoute.name)!.stack.map((page) => page.routeData.name);

void main() {
  setUp(() {
    configureDependencies();
    getIt<Talker>().configure(settings: TalkerSettings(useConsoleLogs: false));
  });
  tearDown(() => getIt.reset());

  testWidgets('retries the same dated replay and preserves verification if the leaderboard fails', (tester) async {
    final record = twoFloorReference.record;
    final firstSubmission = Completer<http.Response>();
    final submissions = <Object?>[];
    var leaderboardRequests = 0;
    final serverRun = {
      'id': 5,
      'date': '2026-11-23',
      'score': 210,
      'depth': 2,
      'kills': 1,
      'status': 'escaped',
      'state_hash': 'DAB6FA8F',
    };
    final attempt = {
      'id': 'bound-attempt',
      'date': '2026-11-23',
      'seed': record.daySeed,
      'rules': 3,
      'status': 'open',
      'result': null,
    };
    await getIt.reset();
    configureDependencies(
      apiUrl: 'http://127.0.0.1:8000',
      client: MockClient((request) async {
        switch (request.url.path) {
          case '/api/day':
            return http.Response(jsonEncode({'date': '2026-11-23', 'seed': record.daySeed, 'rules': 3}), 200);
          case '/api/auth/refresh':
            return http.Response('{"access_token":"access","expires_in":900,"account_id":"owner"}', 200);
          case '/api/auth/account':
            return http.Response('{"email_verified":false,"email_hint":null,"password_change_enabled":false}', 200);
          case '/api/attempts':
            expect(request.headers['authorization'], 'Bearer access');
            if (request.method == 'GET') return http.Response('{"attempt":null}', 200);
            return http.Response(jsonEncode({'attempt': attempt, 'can_initialize': true}), 201);
          case '/api/runs':
            expect(request.headers['authorization'], 'Bearer access');
            submissions.add(jsonDecode(request.body));
            return submissions.length == 1 ? firstSubmission.future : http.Response(jsonEncode(serverRun), 200);
          case '/api/graves':
            expect(request.method, 'GET');
            expect(request.headers['authorization'], 'Bearer access');
            final query = request.url.queryParameters;
            expect(query['date'], '2026-11-23');
            return http.Response(
              jsonEncode({'date': '2026-11-23', 'floor': int.parse(query['floor']!), 'graves': []}),
              200,
            );
          case '/api/leaderboard':
            expect(request.url.queryParameters, {'date': '2026-11-23'});
            leaderboardRequests++;
            if (leaderboardRequests == 1) return http.Response('', 503);
            return http.Response(
              jsonEncode({
                'date': '2026-11-23',
                'runs': [
                  {...serverRun, 'id': 2, 'score': 220},
                  serverRun,
                ],
              }),
              200,
            );
          default:
            fail('Unexpected request: ${request.url}');
        }
      }),
    );
    await getIt.unregister<LocalAttempts>();
    getIt.registerSingleton(LocalAttempts(getIt<DailyApi>().serverKey, storage: MemoryAttemptStorage()));
    getIt<Talker>().configure(settings: TalkerSettings(useConsoleLogs: false));
    await _pumpApp(tester, locale: const Locale('en'));
    expect(find.text('Dungeon for 11/23/2026'), findsOneWidget);
    await tester.tap(find.text('Start run'));
    await _advanceTransition(tester);
    final cubit = tester.element(find.byType(GameView)).read<GameCubit>();
    for (final action in record.actions) {
      cubit.act(action);
      await tester.pump();
    }
    await _advanceTransition(tester);

    expect(find.text('205'), findsOneWidget);
    expect(find.text('Sending run for verification…'), findsOneWidget);
    firstSubmission.complete(http.Response('', 503));
    await tester.pumpAndSettle();
    expect(find.text('Could not verify the run'), findsOneWidget);
    expect(find.text('Play again'), findsNothing);
    await tester.tap(find.text('Retry verification'));
    await tester.pumpAndSettle();

    expect(submissions, List.filled(2, {'attempt_id': 'bound-attempt', 'record': record.encode()}));
    expect(find.text('Verified score: 210'), findsOneWidget);
    expect(find.text('Could not load the leaderboard'), findsOneWidget);
    await tester.tap(find.text('Retry leaderboard'));
    await tester.pumpAndSettle();

    expect(submissions, hasLength(2));
    expect(leaderboardRequests, 2);
    expect(find.text('Top 10 for 11/23/2026'), findsOneWidget);
    expect(find.text('220'), findsOneWidget);
    expect(find.text('Your run'), findsOneWidget);
    expect(find.text('Play again'), findsNothing);
  });

  testWidgets('a conflicting run displays the entire result already verified by the server', (tester) async {
    final record = twoFloorReference.record;
    final run = {
      'id': 42,
      'date': '2026-11-23',
      'score': 86,
      'depth': 1,
      'kills': 7,
      'status': 'dead',
      'state_hash': 'FEDCBA98',
    };
    final attempt = {
      'id': 'bound-attempt',
      'date': '2026-11-23',
      'seed': record.daySeed,
      'rules': RunRecord.formatVersion,
      'status': 'open',
      'result': null,
    };
    var submissions = 0;
    await getIt.reset();
    configureDependencies(
      apiUrl: 'http://127.0.0.1:8000',
      client: MockClient((request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', '/api/day'):
            return http.Response(
              jsonEncode({'date': '2026-11-23', 'seed': record.daySeed, 'rules': RunRecord.formatVersion}),
              200,
            );
          case ('POST', '/api/auth/refresh'):
            return http.Response('{"access_token":"access","expires_in":900,"account_id":"owner"}', 200);
          case ('GET', '/api/auth/account'):
            return http.Response('{"email_verified":false,"email_hint":null,"password_change_enabled":false}', 200);
          case ('POST', '/api/attempts'):
            return http.Response(jsonEncode({'attempt': attempt, 'can_initialize': true}), 201);
          case ('POST', '/api/runs'):
            submissions++;
            expect(jsonDecode(request.body), {'attempt_id': 'bound-attempt', 'record': record.encode()});
            return http.Response('{"error":"attempt_already_verified"}', 409);
          case ('GET', '/api/attempts'):
            expect(request.url.queryParameters, {'date': '2026-11-23'});
            return http.Response(
              jsonEncode({
                'attempt': submissions == 0 ? null : {...attempt, 'status': 'verified', 'result': run},
              }),
              200,
            );
          case ('GET', '/api/graves'):
            final floor = int.parse(request.url.queryParameters['floor']!);
            return http.Response(jsonEncode({'date': '2026-11-23', 'floor': floor, 'graves': []}), 200);
          case ('GET', '/api/runs/42/grave'):
            return http.Response('{"can_publish":true,"grave":null}', 200);
          case ('GET', '/api/leaderboard'):
            return http.Response('{"date":"2026-11-23","runs":[]}', 200);
          default:
            fail('Unexpected request: ${request.url}');
        }
      }),
    );
    await getIt.unregister<LocalAttempts>();
    getIt.registerSingleton(LocalAttempts(getIt<DailyApi>().serverKey, storage: MemoryAttemptStorage()));
    getIt<Talker>().configure(settings: TalkerSettings(useConsoleLogs: false));
    await _pumpApp(tester, locale: const Locale('en'));
    await tester.tap(find.text('Start run'));
    await _advanceTransition(tester);
    final cubit = tester.element(find.byType(GameView)).read<GameCubit>();
    for (final action in record.actions) {
      cubit.act(action);
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(submissions, 1);
    expect(find.text('Died'), findsOneWidget);
    for (final value in ['1', '7', '86', 'FEDCBA98']) {
      expect(find.text(value), findsOneWidget);
    }
    for (final localValue in ['You escaped', '2', '205', 'DAB6FA8F']) {
      expect(find.text(localValue), findsNothing);
    }
    expect(find.text('Verified score: 86'), findsOneWidget);
    expect(find.text('Leave reaction'), findsOneWidget);
    expect(find.text('Watch replay'), findsOneWidget);
    expect(find.text('Retry verification'), findsNothing);
  });

  testWidgets(
    'descending keeps the game open and Enter finishes at the campfire',
    variant: const TargetPlatformVariant({TargetPlatform.macOS}),
    (tester) async {
      final record = twoFloorReference.record;
      final cubit = await _startRun(tester, record.daySeed);
      final descent = record.actions.indexOf(const Descend());
      record.actions.take(descent).forEach(cubit.act);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();

      expect(_routeNames(), [MenuRoute.name, GameRoute.name]);
      expect(find.text('Глубина 2'), findsOneWidget);
      expect(find.text('Ты спускаешься…'), findsOneWidget);

      record.actions.skip(descent + 1).take(record.actions.length - descent - 2).forEach(cubit.act);
      await tester.pump();
      expect(find.text('Enter — завершить забег'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await _advanceTransition(tester);

      expect(_routeNames(), [MenuRoute.name, ResultRoute.name]);
      expect(find.text('DAB6FA8F'), findsOneWidget);
    },
  );

  testWidgets('the mobile campfire button opens the result and retry starts the same seed', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final record = twoFloorReference.record;
    final cubit = await _startRun(tester, record.daySeed);
    final descent = record.actions.indexOf(const Descend());
    record.actions.take(descent).forEach(cubit.act);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Спуститься'));
    await tester.pump();

    expect(_routeNames(), [MenuRoute.name, GameRoute.name]);
    expect(find.text('Глубина 2'), findsOneWidget);

    record.actions.skip(descent + 1).take(record.actions.length - descent - 2).forEach(cubit.act);
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('Завершить забег'));
    await _advanceTransition(tester);

    expect(find.text('Ты выбрался'), findsOneWidget);
    expect(find.text('Счёт'), findsOneWidget);
    expect(find.text('205'), findsOneWidget);
    expect(find.text('Глубина'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Убито'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('DAB6FA8F'), findsOneWidget);
    expect(_routeNames(), [MenuRoute.name, ResultRoute.name]);

    await tester.tap(find.text('Ещё раз'));
    await _advanceTransition(tester);

    expect(tester.widget<GamePage>(find.byType(GamePage)).daySeed, record.daySeed);
    expect(_routeNames(), [MenuRoute.name, GameRoute.name]);
    final replay = tester.element(find.byType(GameView)).read<GameCubit>().state as GamePlaying;
    expect(replay.game.floorNumber, 1);
    expect(replay.game.turn, 0);
  });

  testWidgets('death shows the killer and the menu button returns to the start', (tester) async {
    final record = referenceRuns.singleWhere((run) => run.expectedStatus == RunStatus.dead).record;
    final cubit = await _startRun(tester, record.daySeed);
    record.actions.forEach(cubit.act);
    await _advanceTransition(tester);

    expect(find.text('Убит: гоблин'), findsOneWidget);
    expect(find.text('Могилы доступны в сетевом забеге после подтверждения результата.'), findsOneWidget);
    expect(find.text('Смотреть повтор'), findsNothing);
    expect(find.text('40'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('FDCF851D'), findsOneWidget);
    await tester.tap(find.text('В меню'));
    await tester.pumpAndSettle();

    expect(find.text('Начать забег'), findsOneWidget);
    expect(_routeNames(), [MenuRoute.name]);
    expect(find.text('В меню'), findsNothing);
  });

  testWidgets('opening the result URL without a summary goes to the menu', (tester) async {
    await _openApp(tester, 2, path: '/result');

    expect(find.text('Начать забег'), findsOneWidget);
    expect(_routeNames(), [MenuRoute.name]);
    expect(tester.takeException(), isNull);
  });
}
