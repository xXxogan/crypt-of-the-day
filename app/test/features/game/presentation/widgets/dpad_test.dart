import 'package:crypt_engine/crypt_engine.dart';
import 'package:crypt_of_the_day/app/theme/app_theme.dart';
import 'package:crypt_of_the_day/features/game/presentation/widgets/dpad.dart';
import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<List<GameAction>> _pump(
  WidgetTester tester, {
  Tile? interactionTile,
  ValueChanged<Direction?>? onPreview,
}) async {
  final actions = <GameAction>[];
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      locale: const Locale('ru'),
      localizationsDelegates: AppLocalizationsSetup.delegates,
      supportedLocales: AppLocalizationsSetup.supportedLocales,
      home: Scaffold(
        body: Center(
          child: Dpad(onAction: actions.add, interactionTile: interactionTile, onPreview: onPreview),
        ),
      ),
    ),
  );
  return actions;
}

void main() {
  const arrows = {
    '↑': Move(Direction.n),
    '↗': Move(Direction.ne),
    '→': Move(Direction.e),
    '↘': Move(Direction.se),
    '↓': Move(Direction.s),
    '↙': Move(Direction.sw),
    '←': Move(Direction.w),
    '↖': Move(Direction.nw),
  };

  testWidgets('each arrow sends its move, the centre waits', (tester) async {
    final actions = await _pump(tester);
    for (final MapEntry(:key, :value) in arrows.entries) {
      await tester.tap(find.text(key));
      expect(actions.last, value, reason: key);
    }
    await tester.tap(find.text('·'));
    expect(actions.last, const Wait());
    expect(actions, hasLength(9));
  });

  testWidgets('holding an arrow previews the move and cancelling spends no turn', (tester) async {
    final previews = <Direction?>[];
    final actions = await _pump(tester, onPreview: previews.add);
    final gesture = await tester.startGesture(tester.getCenter(find.text('→')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(previews, [Direction.e]);
    expect(actions, isEmpty);

    await gesture.cancel();
    await tester.pump();
    expect(previews, [Direction.e, null]);
    expect(actions, isEmpty);
  });

  testWidgets('descend is inert off the stairs and works on them', (tester) async {
    final off = await _pump(tester);
    await tester.tap(find.text('>'), warnIfMissed: false);
    expect(off, isEmpty);

    final on = await _pump(tester, interactionTile: Tile.stairsDown);
    await tester.tap(find.text('>'));
    expect(on, [const Descend()]);
  });

  testWidgets('the interaction button can finish at a campfire', (tester) async {
    final actions = await _pump(tester, interactionTile: Tile.campfire);
    expect(find.text('>'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Завершить забег'));
    expect(actions, [const Finish()]);
  });

  testWidgets('buttons carry screen reader labels', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, interactionTile: Tile.stairsDown);
    expect(find.bySemanticsLabel('Ждать'), findsOneWidget);
    expect(find.bySemanticsLabel('Спуститься'), findsOneWidget);
    expect(find.bySemanticsLabel('Шаг вверх'), findsOneWidget);
    handle.dispose();
  });

  test('size fits the 3×3 block plus the descend button', () {
    expect(Dpad.size, const Size(3 * Dpad.buttonSize + 2 * Dpad.gap, 4 * Dpad.buttonSize + 3 * Dpad.gap));
  });

  test('visible on phones always, elsewhere only when narrow', () {
    expect(Dpad.visibleFor(width: 1200, platform: TargetPlatform.android, isWeb: false), isTrue);
    expect(Dpad.visibleFor(width: 1200, platform: TargetPlatform.iOS, isWeb: false), isTrue);
    expect(Dpad.visibleFor(width: 375, platform: TargetPlatform.macOS, isWeb: true), isTrue);
    expect(Dpad.visibleFor(width: 1200, platform: TargetPlatform.android, isWeb: true), isFalse);
    expect(Dpad.visibleFor(width: 1200, platform: TargetPlatform.macOS, isWeb: false), isFalse);
  });
}
