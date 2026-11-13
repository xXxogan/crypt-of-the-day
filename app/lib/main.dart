import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:talker_bloc_logger/talker_bloc_logger.dart';
import 'package:talker_flutter/talker_flutter.dart';

import 'app/crypt_of_the_day_app.dart';
import 'app/di/injection.dart';
import 'app/theme/app_fonts.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppFonts.ensureLoaded();
  configureDependencies();
  final talker = getIt<Talker>();
  Bloc.observer = TalkerBlocObserver(talker: talker);
  FlutterError.onError = (details) => talker.handle(details.exception, details.stack);
  runApp(const CryptOfTheDayApp());
}
