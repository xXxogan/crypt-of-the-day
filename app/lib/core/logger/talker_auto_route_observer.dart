import 'package:auto_route/auto_route.dart';
import 'package:flutter/widgets.dart';
import 'package:talker/talker.dart';

class TalkerAutoRouteObserver extends AutoRouterObserver {
  TalkerAutoRouteObserver(this._talker);

  final Talker _talker;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _talker.info('route push ${route.settings.name} (from ${previousRoute?.settings.name})');

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _talker.info('route pop ${route.settings.name} (to ${previousRoute?.settings.name})');

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _talker.info('route replace ${oldRoute?.settings.name} -> ${newRoute?.settings.name}');

  @override
  void didInitTabRoute(TabPageRoute route, TabPageRoute? previousRoute) => _talker.info('tab init ${route.name}');

  @override
  void didChangeTabRoute(TabPageRoute route, TabPageRoute previousRoute) =>
      _talker.info('tab change ${previousRoute.name} -> ${route.name}');
}
