import 'package:crypt_of_the_day/app/theme/app_theme.dart';
import 'package:crypt_of_the_day/features/game/presentation/cubit/game_cubit.dart';
import 'package:crypt_of_the_day/features/game/presentation/flame/field_metrics.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_log.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/game_view.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final cubit = GameCubit()..start(1);
  addTearDown(cubit.close);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      locale: const Locale('ru'),
      localizationsDelegates: AppLocalizationsSetup.delegates,
      supportedLocales: AppLocalizationsSetup.supportedLocales,
      home: Scaffold(
        body: BlocProvider.value(value: cubit, child: const GameView()),
      ),
    ),
  );
  await tester.pump();
}

GameLog _log(WidgetTester tester) => tester.widget<GameLog>(find.byType(GameLog));

void main() {
  testWidgets('narrow: one-line HUD on top, 2-line log below, no side panel', (tester) async {
    await _pump(tester, const Size(375, 800));
    expect(_log(tester).lines, 2);
    expect(find.text('HP 20/20 · Глубина 1 · Убито 0 · Ход 0'), findsOneWidget);
    expect(find.byKey(const ValueKey('game-side-panel')), findsNothing);
  });

  testWidgets('wide: side panel of fixed width with HUD lines and a 6-line log', (tester) async {
    await _pump(tester, const Size(1200, 800));
    expect(_log(tester).lines, 6);
    final panel = find.byKey(const ValueKey('game-side-panel'));
    expect(panel, findsOneWidget);
    expect(tester.getSize(panel).width, FieldMetrics.sidePanelWidth);
    for (final line in ['HP 20/20', 'Глубина 1', 'Убито 0', 'Ход 0']) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
  });
}
