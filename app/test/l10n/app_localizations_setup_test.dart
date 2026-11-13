import 'dart:ui';

import 'package:crypt_of_the_day/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppLocalizationsSetup.resolve', () {
    test('english system locale gives english', () {
      expect(
        AppLocalizationsSetup.resolve(const [Locale('en', 'US')], AppLocalizationsSetup.supportedLocales),
        const Locale('en'),
      );
    });

    test('russian system locale gives russian', () {
      expect(
        AppLocalizationsSetup.resolve(const [Locale('ru', 'RU')], AppLocalizationsSetup.supportedLocales),
        const Locale('ru'),
      );
    });

    test('unsupported or missing locale falls back to russian', () {
      expect(
        AppLocalizationsSetup.resolve(const [Locale('de')], AppLocalizationsSetup.supportedLocales),
        const Locale('ru'),
      );
      expect(AppLocalizationsSetup.resolve(null, AppLocalizationsSetup.supportedLocales), const Locale('ru'));
    });

    test('first supported locale in preference list wins', () {
      expect(
        AppLocalizationsSetup.resolve(const [Locale('de'), Locale('en')], AppLocalizationsSetup.supportedLocales),
        const Locale('en'),
      );
    });
  });
}
