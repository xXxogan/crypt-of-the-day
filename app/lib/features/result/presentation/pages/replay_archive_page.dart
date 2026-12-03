import 'package:flutter/material.dart';

import '../../../../core/network/daily_api.dart';
import '../../../../l10n/l10n.dart';
import '../../../menu/data/models/day_seed.dart';
import '../widgets/daily_leaderboard.dart';
import 'replay_page.dart';

class ReplayArchivePage extends StatefulWidget {
  const ReplayArchivePage({super.key, required this.api});

  final DailyApi api;

  @override
  State<ReplayArchivePage> createState() => _ReplayArchivePageState();
}

class _ReplayArchivePageState extends State<ReplayArchivePage> {
  late Future<DaySeed> _today = widget.api.getToday();
  DateTime? _selected;

  Future<void> _chooseDate(DateTime selected, DateTime latest) async {
    final date = await showDatePicker(
      context: context,
      initialDate: selected,
      firstDate: DateTime(2026, 1, 1),
      lastDate: latest,
    );
    if (date != null && mounted) {
      setState(() => _selected = DateTime.utc(date.year, date.month, date.day));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.replayArchive)),
      body: FutureBuilder<DaySeed>(
        future: _today,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final day = snapshot.data;
          if (day == null) {
            return Center(
              child: Column(
                mainAxisSize: .min,
                children: [
                  Text(l10n.resultLeaderboardError),
                  TextButton(
                    onPressed: () {
                      final today = widget.api.getToday();
                      setState(() {
                        _today = today;
                      });
                    },
                    child: Text(l10n.resultLeaderboardRetry),
                  ),
                ],
              ),
            );
          }
          final latest = day.date.subtract(const Duration(days: 1));
          final date = _selected ?? latest;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  OutlinedButton(onPressed: () => _chooseDate(date, latest), child: Text(l10n.replayChooseDate)),
                  const SizedBox(height: 20),
                  DailyLeaderboard(
                    key: ValueKey(date),
                    api: widget.api,
                    date: date,
                    onOpen: (run) => ReplayPage.open(context, widget.api, date, run.id),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
