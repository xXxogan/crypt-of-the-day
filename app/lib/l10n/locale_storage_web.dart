import 'package:web/web.dart';

const _key = 'crypt.language';

Future<String?> readLanguage() async => window.localStorage.getItem(_key);

Future<void> writeLanguage(String language) async {
  window.localStorage.setItem(_key, language);
  window.dispatchEvent(Event('crypt-language-changed'));
}
