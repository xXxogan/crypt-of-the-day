import 'package:auto_route/auto_route.dart';

import 'app_router.dart';

/// Аргументы маршрутов не живут в URL: после перезагрузки web или hot restart
/// auto_route восстанавливает такой маршрут без них и страница падает.
/// Без аргументов отправляем в меню.
class RouteArgsGuard extends AutoRouteGuard {
  const RouteArgsGuard();

  @override
  void onNavigation(NavigationResolver resolver, StackRouter router) {
    if (resolver.route.args != null) {
      resolver.next();
      return;
    }
    resolver.next(false);
    router.replaceAll([const MenuRoute()]);
  }
}
