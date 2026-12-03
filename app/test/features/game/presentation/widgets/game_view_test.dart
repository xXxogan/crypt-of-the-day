import 'dart:async';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_engine/reference_runs.dart';
import 'package:crypt_of_the_day/core/network/daily_api.dart';
import 'package:crypt_of_the_day/core/network/local_attempts.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_state.dart';
import 'package:crypt_of_the_day/app/theme/app_theme.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_cubit.dart';
import 'package:crypt_of_the_day/features/game/presentation/flame/crypt_game.dart';
import 'package:crypt_of_the_day/features/game/presentation/flame/field_metrics.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_hud.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_log.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_view.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flame/game.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/dpad.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talker/talker.dart';

Future<GameCubit> _pump(
  WidgetTester tester,
  Size size, {
  int seed = 1,
  DateTime? date,
  ActiveAttempt? attempt,
  Future<List<DailyGrave>> Function(DateTime, int)? loadGraves,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final cubit = GameCubit(Talker(settings: TalkerSettings(enabled: false)));
  if (attempt == null) {
    cubit.start(seed);
  } else {
    cubit.resume(attempt);
  }
  addTearDown(cubit.close);
  await tester.pumpWidget(_gameApp(cubit, GameView(attemptDate: date, loadGraves: loadGraves)));
  await tester.pump();
  return cubit;
}

Widget _gameApp(GameCubit cubit, GameView view) => MaterialApp(
  theme: AppTheme.dark(),
  locale: const Locale('ru'),
  localizationsDelegates: AppLocalizationsSetup.delegates,
  supportedLocales: AppLocalizationsSetup.supportedLocales,
  home: Scaffold(
    body: BlocProvider.value(value: cubit, child: view),
  ),
);

Future<ActiveAttempt> _newAttempt(DateTime date, int seed) async {
  final local = LocalAttempts('server', storage: MemoryAttemptStorage());
  final intent = await local.intent('owner', date);
  return local.open('owner', DailyAttempt('attempt', date, seed), startKey: intent);
}

GameLog _log(WidgetTester tester) => tester.widget<GameLog>(find.byType(GameLog));

void _expectHud(WidgetTester tester) {
  for (final line in ['HP 20/20', 'Глубина 1', 'Убито 0', 'Ход 0']) {
    expect(find.text(line), findsOneWidget, reason: line);
  }
  final meter = tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator));
  expect(meter.value, 1);
}

void main() {
  testWidgets('reads only explored graves without advancing a turn and discards an earlier floor response', (
    tester,
  ) async {
    final date = DateTime.utc(2026, 12, 1);
    final record = twoFloorReference.record;
    final secondFloor = GameSession.replay(
      record.daySeed,
      record.actions.takeWhile((action) => action is! Descend).followedBy([const Descend()]).toList(),

    ).state;
    final first = Completer<List<DailyGrave>>();
    final second = Completer<List<DailyGrave>>();
    final floors = <int>[];
    final cubit = await _pump(
      tester,
      const Size(390, 844),
      date: date,
      seed: record.daySeed,
      loadGraves: (day, floor) {
        expect(day, date);
        floors.add(floor);
        return floor == 1 ? first.future : second.future;
      },
    );
    expect(find.text('Могилы'), findsNothing);

    for (final action in record.actions) {
      cubit.act(action);
      if (action is Descend) break;
    }
    await tester.pump();
    expect(floors, [1, 2]);
    first.complete([DailyGrave(id: 1, date: date, floor: 1, pos: secondFloor.playerPos, message: 'Previous floor')]);
    await tester.pump();
    expect(find.text('Могилы'), findsNothing);
    second.complete([
      DailyGrave(id: 3, date: date, floor: 2, pos: secondFloor.playerPos, message: 'Visible grave'),
      DailyGrave(id: 2, date: date, floor: 2, pos: const Pos(0, 0), message: 'Unexplored grave'),
    ]);
    await tester.pump();
    final turn = (cubit.state as GamePlaying).game.turn;
    final graveAction = find.widgetWithText(FilledButton, 'Могилы');
    expect(graveAction, findsOneWidget);
    final focus = tester.widget<FilledButton>(graveAction).focusNode!;
    for (var index = 0; index < 12 && !focus.hasPrimaryFocus; index++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    expect(focus.hasPrimaryFocus, isTrue, reason: FocusManager.instance.primaryFocus?.toString());
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    expect(find.text('Visible grave'), findsOneWidget);
    expect(find.text('Unexplored grave'), findsNothing);
    expect(find.text('Previous floor'), findsNothing);
    expect((cubit.state as GamePlaying).game.turn, turn);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Visible grave'), findsNothing);
    expect((cubit.state as GamePlaying).game.turn, turn);
  });

  testWidgets('still accepts and saves a swipe after the floor request fails', (tester) async {
    final date = DateTime.utc(2026, 12, 1);
    final attempt = await _newAttempt(date, 1);
    final floorResponse = Completer<List<DailyGrave>>();
    final cubit = await _pump(
      tester,
      const Size(390, 844),
      date: date,
      attempt: attempt,
      loadGraves: (requestedDate, floor) {
        expect((requestedDate, floor), (date, 1));
        return floorResponse.future;
      },
    );

    floorResponse.completeError(const DailyApiError(status: 503));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('Могилы'), findsNothing);
    await tester.drag(find.byType(GameWidget<CryptGame>), const Offset(100, 0));
    await tester.pump();

    expect((cubit.state as GamePlaying).game.turn, 1);
    expect(attempt.restore().session.log, [const Move(Direction.e)]);
  });

  testWidgets('ignores a delayed response for another date on the same floor', (tester) async {
    final oldDay = DateTime.utc(2026, 12, 1);
    final newDay = DateTime.utc(2026, 12, 2);
    final oldResponse = Completer<List<DailyGrave>>();
    final newResponse = Completer<List<DailyGrave>>();
    final requests = <(DateTime, int)>[];
    Future<List<DailyGrave>> load(DateTime date, int floor) {
      requests.add((date, floor));
      return date == oldDay ? oldResponse.future : newResponse.future;
    }

    final cubit = await _pump(tester, const Size(390, 844), date: oldDay, loadGraves: load);
    final pos = (cubit.state as GamePlaying).game.playerPos;
    await tester.pumpWidget(_gameApp(cubit, GameView(attemptDate: newDay, loadGraves: load)));
    await tester.pump();
    expect(requests, [(oldDay, 1), (newDay, 1)]);

    newResponse.complete([DailyGrave(id: 2, date: newDay, floor: 1, pos: pos, message: 'Current day')]);
    await tester.pump();
    oldResponse.complete([DailyGrave(id: 1, date: oldDay, floor: 1, pos: pos, message: 'Previous day')]);
    await tester.pump();
    await tester.tap(find.text('Могилы'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('Current day'), findsOneWidget);
    expect(find.text('Previous day'), findsNothing);
  });

  testWidgets('does not request graves without a server attempt date', (tester) async {
    await _pump(
      tester,
      const Size(390, 844),
      loadGraves: (date, floor) async => fail('Offline play requested graves for $date on floor $floor'),
    );
    expect(find.text('Могилы'), findsNothing);
  });

  testWidgets('replays the same command prefix and hash with and without a loaded grave', (tester) async {
    final date = DateTime.utc(2026, 12, 1);
    final record = twoFloorReference.record;
    final prefix = record.actions.take(10).toList();
    final position = GameSession.start(record.daySeed).state.playerPos;
    final hashes = <int>[];
    for (final graves in <List<DailyGrave>>[
      [DailyGrave(id: 1, date: date, floor: 1, pos: position, message: 'Visible grave')],
      [],
    ]) {
      // Re-create the route and its grave state for the comparison.
      await tester.pumpWidget(const SizedBox.shrink());
      final attempt = await _newAttempt(date, record.daySeed);
      final cubit = await _pump(
        tester,
        const Size(390, 844),
        date: date,
        attempt: attempt,
        loadGraves: (_, _) async => graves,
      );
      expect(find.text('Могилы'), graves.isEmpty ? findsNothing : findsOneWidget);
      for (final action in prefix) {
        cubit.act(action);
        await tester.pump();
      }
      final session = attempt.restore().session;
      expect(session.log, prefix);
      hashes.add(session.stateHash());
    }

    final expected = GameSession.replay(record.daySeed, prefix).stateHash();
    expect(hashes, [expected, expected]);
  });

  testWidgets('narrow: health and stats on top, 2-line log below, no side panel', (tester) async {
    await _pump(tester, const Size(390, 844));
    expect(_log(tester).lines, 2);
    _expectHud(tester);
    expect(find.bySemanticsLabel('HP 20/20'), findsOneWidget);
    expect(find.byKey(const ValueKey('game-side-panel')), findsNothing);
  });

  testWidgets('wide: side panel of fixed width with HUD lines and a 6-line log', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await _pump(tester, const Size(1280, 720));
    expect(_log(tester).lines, 6);
    final panel = find.byKey(const ValueKey('game-side-panel'));
    expect(panel, findsOneWidget);
    expect(tester.getSize(panel).width, FieldMetrics.sidePanelWidth);
    _expectHud(tester);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('system reduced motion selects a static scene in the game', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(tester, const Size(375, 800));
    final widget = tester.widget<GameWidget<CryptGame>>(find.byType(GameWidget<CryptGame>));
    expect(widget.game!.reduceMotion, isTrue);
  });

  testWidgets('trying to finish away from a campfire shows the campfire message', (tester) async {
    final cubit = await _pump(tester, const Size(375, 800));
    cubit.act(const Finish());
    await tester.pump();

    expect(find.text('Встань на клетку с костром, чтобы завершить забег'), findsOneWidget);
    expect((cubit.state as GamePlaying).game.turn, 0);
  });

  group('swipes', () {
    int turn(GameCubit cubit) => (cubit.state as GamePlaying).game.turn;

    testWidgets('right swipe crosses one shared edge in one turn', (tester) async {
      final cubit = await _pump(tester, const Size(375, 800));
      final start = (cubit.state as GamePlaying).game.playerPos;
      await tester.drag(find.byType(GameWidget<CryptGame>), const Offset(100, 0));
      await tester.pump();
      expect(turn(cubit), 1);
      expect((cubit.state as GamePlaying).game.playerPos, start + Direction.e);
    });

    testWidgets('short drag does nothing', (tester) async {
      final cubit = await _pump(tester, const Size(375, 800));
      await tester.drag(find.byType(GameWidget<CryptGame>), const Offset(10, 0));
      await tester.pump();
      expect(turn(cubit), 0);
    });
  });

  testWidgets('landscape phone: field fills the screen, HUD, log and D-pad float over it', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await _pump(tester, const Size(932, 390));
    expect(find.byKey(const ValueKey('game-side-panel')), findsNothing);
    expect(tester.getSize(find.byType(GameWidget<CryptGame>)), const Size(932, 390));
    _expectHud(tester);
    expect(tester.getSize(find.byType(GameHud)).height, lessThanOrEqualTo(40));
    expect(find.byType(Dpad), findsOneWidget);
    expect(_log(tester).lines, 2);
    debugDefaultTargetPlatformOverride = null;
  });
}
