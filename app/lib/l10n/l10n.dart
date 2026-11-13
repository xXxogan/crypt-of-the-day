import 'package:flutter/widgets.dart';

import 'app_localizations.dart';

export 'app_localizations.dart';

abstract final class AppLocalizationsSetup {
  static const fallbackLocale = Locale('ru');

  static const supportedLocales = AppLocalizations.supportedLocales;

  static const delegates = AppLocalizations.localizationsDelegates;

  static Locale resolve(List<Locale>? preferred, Iterable<Locale> supported) {
    for (final locale in preferred ?? const <Locale>[]) {
      for (final candidate in supported) {
        if (candidate.languageCode == locale.languageCode) return candidate;
      }
    }
    return fallbackLocale;
  }
}

extension AppLocalizationsX on BuildContext {
  AppLocalizations get l10n => AppLocalizations.of(this);
}
