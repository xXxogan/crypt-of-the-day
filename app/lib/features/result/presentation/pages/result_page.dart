import 'package:auto_route/auto_route.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';

import '../../../../app/di/injection.dart';
import '../../../../app/router/app_router.dart';
import '../../../../core/network/daily_api.dart';
import '../../../../l10n/l10n.dart';
import '../../../game/presentation/widgets/event_text.dart';
import '../../data/models/run_summary.dart';
import '../widgets/run_verification.dart';

@RoutePage()
class ResultPage extends StatelessWidget {
  const ResultPage({super.key, required this.summary});

  final RunSummary summary;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final api = getIt.maybeGet<DailyApi>();
    final dayDate = summary.dayDate;
    final title = switch ((summary.status, summary.causeOfDeath)) {
      (RunStatus.escaped, _) => l10n.resultEscaped,
      (RunStatus.dead, final killer?) => l10n.resultDied(EventText.monster(l10n, killer)),
      _ => throw StateError('Invalid outcome for a finished run: ${summary.status}'),
    };
    final rows = [
      (l10n.resultDepth, '${summary.depth}'),
      (l10n.resultKills, '${summary.kills}'),
      (l10n.resultScore, '${summary.score}'),
      (l10n.resultHash, summary.stateHash.toRadixString(16).padLeft(8, '0').toUpperCase()),
    ];

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                mainAxisSize: .min,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.headlineMedium?.copyWith(color: theme.colorScheme.primary),
                    textAlign: .center,
                  ),
                  const SizedBox(height: 24),
                  Table(
                    columnWidths: const {0: FlexColumnWidth(), 1: IntrinsicColumnWidth()},
                    children: [
                      for (final (label, value) in rows)
                        TableRow(
                          children: [
                            Padding(padding: const EdgeInsets.fromLTRB(0, 4, 12, 4), child: Text(label)),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Text(value, textAlign: .end),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    alignment: .center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      if (summary.attempt == null)
                        FilledButton(
                          onPressed: () =>
                              context.router.replace(GameRoute(daySeed: summary.record.daySeed, dayDate: dayDate)),
                          child: Text(l10n.resultAgain),
                        ),
                      TextButton(onPressed: context.router.popUntilRoot, child: Text(l10n.resultToMenu)),
                    ],
                  ),
                  if (api != null && dayDate != null) ...[
                    const SizedBox(height: 16),
                    const Divider(),
                    const SizedBox(height: 12),
                    RunVerification(
                      api: api,
                      date: dayDate,
                      record: summary.record,
                      attempt: summary.attempt,
                      onSignIn: () => context.router.replaceAll([const MenuRoute()], updateExistingRoutes: false),
                    ),
                  ] else if (summary.status == RunStatus.dead) ...[
                    const SizedBox(height: 16),
                    Text(l10n.graveRequiresOnline, textAlign: .center),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
