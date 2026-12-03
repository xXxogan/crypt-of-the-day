import 'package:bloc_test/bloc_test.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/app/theme/app_theme.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_cubit.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_state.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_log.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_view.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talker/talker.dart';

GameCubit _startCubit() => GameCubit(Talker(settings: TalkerSettings(enabled: false)))..start(1);

Widget _app(GameCubit cubit, Widget child) => MaterialApp(
  theme: AppTheme.dark(),
  locale: const Locale('ru'),
  localizationsDelegates: AppLocalizationsSetup.delegates,
  supportedLocales: AppLocalizationsSetup.supportedLocales,
  home: Scaffold(
    body: BlocProvider.value(value: cubit, child: child),
  ),
);

void main() {
  group('GameLog', () {
    testWidgets('shows the last N lines in order and skips silent events', (tester) async {
      final cubit = _startCubit();
      final base = cubit.state as GamePlaying;
      final log = <GameEvent>[
        const PlayerBumpedWall(),
        const PlayerMoved(Pos(1, 1)),
        const PlayerAttacked(target: .rat, hit: false, damage: 0),
        const PlayerWaited(),
        const MonsterKilled(.rat),
        const PlayerDescended(),
      ];
      final mock = _MockGameCubit();
      whenListen(mock, const Stream<GameUiState>.empty(), initialState: base.copyWith(log: log));

      await tester.pumpWidget(_app(mock, const GameLog(lines: 3)));

      expect(find.text('Стена.'), findsNothing);
      final shown = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
      expect(shown, ['Ты промахиваешься: крыса', 'Крыса погибает', 'Ты спускаешься…']);
      await cubit.close();
    });

    testWidgets('groups consecutive visible messages before applying the line limit', (tester) async {
      final cubit = _startCubit();
      final base = cubit.state as GamePlaying;
      final log = <GameEvent>[
        const PlayerDescended(),
        const PlayerBumpedWall(),
        const MonsterKilled(.rat),
        const PlayerBumpedWall(),
        const PlayerMoved(Pos(1, 1)),
        const PlayerBumpedWall(),
        const PlayerBumpedWall(),
        const PlayerWaited(),
        const PlayerBumpedWall(),
        const PlayerBumpedWall(),
      ];
      final mock = _MockGameCubit();
      whenListen(mock, const Stream<GameUiState>.empty(), initialState: base.copyWith(log: log));

      await tester.pumpWidget(_app(mock, const GameLog(lines: 3)));

      final shown = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
      expect(shown, ['Стена.', 'Крыса погибает', 'Стена', '×5']);
      expect(find.bySemanticsLabel('Стена ×5'), findsOneWidget);
      await cubit.close();
    });

    testWidgets('long combat messages reserve space for the repetition count', (tester) async {
      final cubit = _startCubit();
      addTearDown(cubit.close);
      final base = cubit.state as GamePlaying;
      const hit = PlayerAttacked(target: .goblin, hit: true, damage: 2);
      final mock = _MockGameCubit();
      whenListen(mock, const Stream<GameUiState>.empty(), initialState: base.copyWith(log: [hit, hit]));
      await tester.pumpWidget(_app(mock, const SizedBox(width: 180, child: GameLog(lines: 1))));

      final count = find.text('×2');
      expect(count, findsOneWidget);
      expect(tester.getRect(count).right, lessThanOrEqualTo(tester.getRect(find.byType(GameLog)).right - 12));
      expect(tester.takeException(), isNull);
    });

    testWidgets('is empty while idle', (tester) async {
      final mock = _MockGameCubit();
      whenListen(mock, const Stream<GameUiState>.empty(), initialState: const GameUiState.idle());

      await tester.pumpWidget(_app(mock, const GameLog(lines: 3)));

      expect(find.byType(Text), findsNothing);
    });
  });

  group('GameView toast', () {
    testWidgets('descend off the stairs shows the snackbar', (tester) async {
      final cubit = _startCubit();
      await tester.pumpWidget(_app(cubit, const GameView()));
      expect(find.text('Здесь нет лестницы'), findsNothing);

      cubit.act(const Descend());
      await tester.pump();

      expect(find.text('Здесь нет лестницы'), findsOneWidget);
      await cubit.close();
    });
  });
}

class _MockGameCubit extends MockCubit<GameUiState> implements GameCubit {}
