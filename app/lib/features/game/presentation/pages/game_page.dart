import 'package:auto_route/auto_route.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../app/di/injection.dart';
import '../../../../app/router/app_router.dart';
import '../../../../core/network/daily_api.dart';
import '../../../../core/network/local_attempts.dart';
import '../../../../l10n/l10n.dart';
import '../cubit/game_cubit.dart';
import '../cubit/game_state.dart';
import '../widgets/widgets.dart';

@RoutePage()
class GamePage extends StatelessWidget {
  const GamePage({super.key, required this.daySeed, this.dayDate, this.attempt});

  final int daySeed;
  final DateTime? dayDate;
  final ActiveAttempt? attempt;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: BlocProvider(
        create: (_) {
          final cubit = getIt<GameCubit>();
          final active = attempt;
          if (active == null) {
            cubit.start(daySeed, dayDate: dayDate);
          } else {
            cubit.resume(active);
          }
          return cubit;
        },
        child: BlocBuilder<GameCubit, GameUiState>(
          buildWhen: (_, state) => state is GameStorageFailed || state is GameTurnLimitReached,
          builder: (context, state) {
            final l10n = context.l10n;
            final message = switch (state) {
              GameStorageFailed() => l10n.attemptStorageError,
              GameTurnLimitReached() => l10n.attemptTurnLimitReached(RunRecord.networkActionLimit),
              _ => null,
            };
            if (message == null) {
              return GameView(attemptDate: attempt?.attempt.date, loadGraves: getIt.maybeGet<DailyApi>()?.graves);
            }
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Semantics(liveRegion: true, child: Text(message, textAlign: TextAlign.center)),
                    TextButton(
                      onPressed: () => context.router.replace(const MenuRoute()),
                      child: Text(l10n.resultToMenu),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
