import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:injectable/injectable.dart';

import '../../features/game/game.dart';
import '../../features/home/home.dart';
import '../../features/menu/menu.dart';
import 'route_args_guard.dart';

part 'app_router.gr.dart';

@lazySingleton
@AutoRouterConfig()
class AppRouter extends RootStackRouter {
  @override
  List<AutoRoute> get routes => [
    AutoRoute(
      page: HomeRoute.page,
      path: '/',
      children: [
        AutoRoute(page: MenuRoute.page, path: '', initial: true),
        AutoRoute(page: GameRoute.page, path: 'game', guards: const [RouteArgsGuard()]),
      ],
    ),
  ];
}
