import 'package:flutter/widgets.dart';

import 'locale_storage_native.dart' if (dart.library.js_interop) 'locale_storage_web.dart' as storage;

final class LocalePreference extends ChangeNotifier {
  LocalePreference._(this._locale, this._write);

  static Future<LocalePreference> load({
    Future<String?> Function() read = storage.readLanguage,
    Future<void> Function(String) write = storage.writeLanguage,
  }) async {
    String? saved;
    try {
      saved = await read();
    } on Object {
      // The app can start with the system language if storage is unavailable.
    }
    final locale = switch (saved) {
      'ru' => const Locale('ru'),
      'en' => const Locale('en'),
      _ => null,
    };
    return LocalePreference._(locale, write);
  }

  final Future<void> Function(String) _write;
  Locale? _locale;
  Future<void> _pendingWrite = Future<void>.value();

  Locale? get locale => _locale;

  Future<void> select(Locale locale) {
    if (locale == _locale) return _pendingWrite;
    if (locale != const Locale('ru') && locale != const Locale('en')) {
      throw ArgumentError.value(locale, 'locale');
    }
    _locale = locale;
    _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _write(locale.languageCode);
      } on Object {
        // Keep the selection for this run even if it cannot be saved.
      }
    });
    notifyListeners();
    return _pendingWrite;
  }
}

class LocalePreferenceScope extends InheritedWidget {
  const LocalePreferenceScope({super.key, required this.preference, required super.child});

  final LocalePreference preference;

  static LocalePreference? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LocalePreferenceScope>()?.preference;

  @override
  bool updateShouldNotify(LocalePreferenceScope oldWidget) => preference != oldWidget.preference;
}
