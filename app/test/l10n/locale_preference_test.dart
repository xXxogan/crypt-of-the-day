import 'dart:async';
import 'dart:convert';

import 'package:crypt_of_the_day/app/crypt_of_the_day_app.dart';
import 'package:crypt_of_the_day/app/di/injection.dart';
import 'package:crypt_of_the_day/features/menu/presentation/pages/menu_page.dart';
import 'package:crypt_of_the_day/l10n/locale_preference.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  tearDown(() => getIt.reset());

  testWidgets('switches the current menu before sign-in and restores English after restart', (tester) async {
    tester.binding.platformDispatcher.localesTestValue = const [Locale('ru', 'RU')];
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);
    String? saved;
    Future<LocalePreference> load() => LocalePreference.load(
      read: () async => saved,
      write: (value) async {
        saved = value;
      },
    );
    var dayRequests = 0;
    void configureNetwork() {
      configureDependencies(
        apiUrl: 'https://game.test',
        client: MockClient((request) async {
          final (status, data) = switch (request.url.path) {
            '/api/day' => (200, {'date': '2026-12-04', 'seed': ++dayRequests, 'rules': 3}),
            '/api/auth/refresh' => (401, {'error': 'session_expired'}),
            '/api/auth/policy' => (
              200,
              {
                'registration_enabled': true,
                'policy': {'version': '1', 'url': 'https://game.test/privacy'},
              },
            ),
            _ => throw StateError('Unexpected URL ${request.url}'),
          };
          return http.Response(jsonEncode(data), status);
        }),
      );
    }

    configureNetwork();
    final initial = await load();
    addTearDown(initial.dispose);
    await tester.pumpWidget(CryptOfTheDayApp(localePreference: initial));
    await tester.pumpAndSettle();
    expect(find.text('Склеп дня'), findsOneWidget);
    expect(find.text('Войти'), findsOneWidget);
    final menu = tester.state(find.byType(MenuPage));
    await tester.enterText(find.byKey(const ValueKey('auth-username')), 'player@example.test');

    await tester.ensureVisible(find.text('English'));
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Crypt of the Day'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('player@example.test'), findsOneWidget);
    expect(tester.state(find.byType(MenuPage)), same(menu));
    expect(dayRequests, 1);
    expect(saved, 'en');

    await tester.pumpWidget(const SizedBox.shrink());
    await getIt.reset();
    configureNetwork();
    final restored = await load();
    addTearDown(restored.dispose);
    await tester.pumpWidget(CryptOfTheDayApp(localePreference: restored));
    await tester.pumpAndSettle();
    expect(find.text('Crypt of the Day'), findsOneWidget);
    final registration = find.byKey(const ValueKey('registration-open'));
    await tester.ensureVisible(registration);
    await tester.tap(registration);
    await tester.pumpAndSettle();
    expect(find.text('Nickname (optional)'), findsOneWidget);
  });

  test('applies the choice while storage is unavailable or writes are pending', () async {
    final firstWrite = Completer<void>();
    final saved = <String>[];
    final preference = await LocalePreference.load(
      read: () async => throw StateError('storage unavailable'),
      write: (value) async {
        if (value == 'en') await firstWrite.future;
        saved.add(value);
      },
    );
    addTearDown(preference.dispose);
    expect(preference.locale, isNull);

    final english = preference.select(const Locale('en'));
    expect(preference.locale, const Locale('en'));
    final russian = preference.select(const Locale('ru'));
    expect(preference.locale, const Locale('ru'));
    await Future<void>.delayed(Duration.zero);
    expect(saved, isEmpty);
    firstWrite.completeError(StateError('storage unavailable'));
    await Future.wait([english, russian]);
    expect(saved, ['ru']);
  });
}
