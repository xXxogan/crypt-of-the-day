import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';
import 'package:talker_flutter/talker_flutter.dart';

@module
abstract class LoggerModule {
  /// TalkerFlutter.init() на iOS/macOS пишет через dart:developer.log — это не видно ни в терминале
  /// `flutter run`, ни в консоли IDE. Поэтому везде stdout через debugPrint; на Apple без ANSI-цветов,
  /// иначе консоль Xcode показывает escape-коды.
  @lazySingleton
  Talker get talker {
    final apple =
        !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.macOS);
    return TalkerFlutter.init(
      logger: TalkerLogger(
        settings: TalkerLoggerSettings(enableColors: !apple),
        output: (message) => debugPrint(message),
      ),
    );
  }
}
