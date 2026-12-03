import 'package:get_it/get_it.dart';
import 'package:http/http.dart' as http;
import 'package:injectable/injectable.dart';

import '../../core/network/daily_api.dart';
import '../../core/network/local_attempts.dart';
import '../../core/network/session_transport.dart';
import '../../features/menu/data/repositories/day_repository.dart';
import 'injection.config.dart';

final getIt = GetIt.instance;

@InjectableInit()
void configureDependencies({String apiUrl = const String.fromEnvironment('CRYPT_API_URL'), http.Client? client}) {
  if (apiUrl.isEmpty) {
    getIt.init(environment: 'local');
    return;
  }

  final api = DailyApi(apiUrl, client ?? http.Client(), session: sessionTransport(apiUrl, client: client));
  getIt.registerSingleton<DailyApi>(api, dispose: (api) => api.close());
  getIt.registerSingleton<LocalAttempts>(LocalAttempts(api.serverKey));
  getIt.registerSingleton<DayRepository>(api);
  getIt.init(environment: 'network');
}
