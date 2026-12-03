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
    final api = getIt.maybeGet<DailyApi>();
    final dayDate = summary.dayDate;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: api != null && dayDate != null
                  ? RunVerification(
                      api: api,
                      date: dayDate,
                      record: summary.record,
                      attempt: summary.attempt,
                      onSignIn: () => context.router.replaceAll([const MenuRoute()], updateExistingRoutes: false),
                      contentBuilder: (verified, feedback) => _content(context, verified: verified, feedback: feedback),
                    )
                  : _content(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, {VerifiedRun? verified, Widget? feedback}) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final localHash = summary.stateHash.toRadixString(16).padLeft(8, '0').toUpperCase();
    final status = verified?.status ?? summary.status;
    final killer = verified == null || verified.stateHash == localHash ? summary.causeOfDeath : null;
    final title = switch ((status, killer)) {
      (RunStatus.escaped, _) => l10n.resultEscaped,
      (RunStatus.dead, final killer?) => l10n.resultDied(EventText.monster(l10n, killer)),
      (RunStatus.dead, null) => l10n.resultLeaderboardDied,
      _ => throw StateError('Invalid outcome for a finished run: $status'),
    };
    final rows = [
      (l10n.resultDepth, '${verified?.depth ?? summary.depth}'),
      (l10n.resultKills, '${verified?.kills ?? summary.kills}'),
      (l10n.resultScore, '${verified?.score ?? summary.score}'),
      (l10n.resultHash, verified?.stateHash ?? localHash),
    ];

    return Column(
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
                    context.router.replace(GameRoute(daySeed: summary.record.daySeed, dayDate: summary.dayDate)),
                child: Text(l10n.resultAgain),
              ),
            TextButton(onPressed: context.router.popUntilRoot, child: Text(l10n.resultToMenu)),
          ],
        ),
        if (feedback != null) ...[
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          feedback,
        ] else if (status == RunStatus.dead) ...[
          const SizedBox(height: 16),
          Text(l10n.graveRequiresOnline, textAlign: .center),
        ],
      ],
    );
  }
}
