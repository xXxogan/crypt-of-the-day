import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/network/daily_api.dart';
import '../../../../l10n/l10n.dart';

class DailyLeaderboard extends StatefulWidget {
  const DailyLeaderboard({super.key, required this.api, required this.date, this.runId, this.onOpen});

  final DailyApi api;
  final DateTime date;
  final int? runId;
  final ValueChanged<VerifiedRun>? onOpen;

  @override
  State<DailyLeaderboard> createState() => _DailyLeaderboardState();
}

class _DailyLeaderboardState extends State<DailyLeaderboard> {
  late Future<List<VerifiedRun>?> _leaderboard;

  @override
  void initState() {
    super.initState();
    _leaderboard = _attempt(widget.api.leaderboard(widget.date));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final number = NumberFormat.decimalPattern(l10n.localeName);
    final leaderboard = _leaderboard;
    return Column(
      children: [
        Semantics(
          header: true,
          child: Text(l10n.resultLeaderboard(widget.date), style: theme.textTheme.titleMedium, textAlign: .center),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<VerifiedRun>?>(
          future: leaderboard,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return _StatusMessage(l10n.resultLeaderboardLoading);
            }
            final runs = snapshot.data;
            if (runs == null) {
              return Column(
                children: [
                  _StatusMessage(l10n.resultLeaderboardError),
                  TextButton(
                    onPressed: () {
                      if (_leaderboard != leaderboard) return;
                      final retry = _attempt(widget.api.leaderboard(widget.date));
                      setState(() {
                        _leaderboard = retry;
                      });
                    },
                    child: Text(l10n.resultLeaderboardRetry),
                  ),
                ],
              );
            }
            if (runs.isEmpty) return _StatusMessage(l10n.resultLeaderboardEmpty);
            return Column(
              children: [
                for (final (index, run) in runs.indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: .start,
                      children: [
                        Text('${number.format(index + 1)}.'),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            run.id == widget.runId
                                ? l10n.resultLeaderboardYou
                                : run.status == RunStatus.escaped
                                ? l10n.resultLeaderboardEscaped
                                : l10n.resultLeaderboardDied,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(number.format(run.score), textAlign: .end),
                        if (widget.onOpen case final open?)
                          IconButton(
                            tooltip: l10n.replayOpen,
                            onPressed: () => open(run),
                            icon: const Icon(Icons.play_arrow),
                          ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

Future<T?> _attempt<T>(Future<T> request) async {
  try {
    return await request;
  } on DailyApiError {
    return null;
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Text(message, textAlign: .center));
}
