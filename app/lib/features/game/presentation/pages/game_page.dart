import 'package:auto_route/auto_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di/injection.dart';
import '../cubit/game_cubit.dart';
import '../widgets/widgets.dart';

@RoutePage()
class GamePage extends StatelessWidget {
  const GamePage({super.key, required this.daySeed});

  final int daySeed;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocProvider(create: (_) => getIt<GameCubit>()..start(daySeed), child: const GameView()),
    );
  }
}
