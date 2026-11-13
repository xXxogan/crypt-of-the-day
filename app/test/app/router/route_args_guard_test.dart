import 'package:auto_route/auto_route.dart';
import 'package:crypt_of_the_day/app/router/app_router.dart';
import 'package:crypt_of_the_day/app/router/route_args_guard.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockResolver extends Mock implements NavigationResolver {}

class _MockRouter extends Mock implements StackRouter {}

class _MockMatch extends Mock implements RouteMatch {}

void main() {
  late _MockResolver resolver;
  late _MockRouter router;
  late _MockMatch match;
  const guard = RouteArgsGuard();

  setUpAll(() => registerFallbackValue(<PageRouteInfo>[]));

  setUp(() {
    resolver = _MockResolver();
    router = _MockRouter();
    match = _MockMatch();
    when(() => resolver.route).thenReturn(match);
    when(() => router.replaceAll(any())).thenAnswer((_) async {});
  });

  test('route with args continues navigation', () {
    when(() => match.args).thenReturn(const GameRouteArgs(daySeed: 1));
    guard.onNavigation(resolver, router);
    verify(() => resolver.next()).called(1);
    verifyNever(() => router.replaceAll(any()));
  });

  test('route without args (web reload) is aborted and replaced by the menu', () {
    when(() => match.args).thenReturn(null);
    guard.onNavigation(resolver, router);
    verify(() => resolver.next(false)).called(1);
    final routes = verify(() => router.replaceAll(captureAny())).captured.single as List<PageRouteInfo>;
    expect(routes.map((r) => r.routeName), [MenuRoute.name]);
  });
}
