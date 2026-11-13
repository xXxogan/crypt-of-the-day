import 'package:flutter/material.dart';
import 'package:talker/talker.dart';

import '../core/logger/logger.dart';
import '../l10n/l10n.dart';
import 'di/injection.dart';
import 'router/app_router.dart';
import 'theme/app_theme.dart';

class CryptOfTheDayApp extends StatefulWidget {
  const CryptOfTheDayApp({super.key});

  @override
  State<CryptOfTheDayApp> createState() => _CryptOfTheDayAppState();
}

class _CryptOfTheDayAppState extends State<CryptOfTheDayApp> {
  late final _routerConfig = getIt<AppRouter>().config(
    navigatorObservers: () => [TalkerAutoRouteObserver(getIt<Talker>())],
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      onGenerateTitle: (context) => context.l10n.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      themeMode: .dark,
      localizationsDelegates: AppLocalizationsSetup.delegates,
      supportedLocales: AppLocalizationsSetup.supportedLocales,
      localeListResolutionCallback: AppLocalizationsSetup.resolve,
      routerConfig: _routerConfig,
    );
  }
}
