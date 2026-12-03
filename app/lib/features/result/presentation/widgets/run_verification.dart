import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';

import '../../../../core/network/daily_api.dart';
import '../../../../core/network/local_attempts.dart';
import '../../../../l10n/l10n.dart';
import '../pages/replay_page.dart';
import 'daily_leaderboard.dart';
import 'grave_publication.dart';

class RunVerification extends StatefulWidget {
  const RunVerification({
    super.key,
    required this.api,
    required this.date,
    required this.record,
    required this.onSignIn,
    this.attempt,
    this.contentBuilder,
  });

  final DailyApi api;
  final DateTime date;
  final RunRecord record;
  final ActiveAttempt? attempt;
  final VoidCallback onSignIn;
  final Widget Function(VerifiedRun? run, Widget feedback)? contentBuilder;

  @override
  State<RunVerification> createState() => _RunVerificationState();
}

class _RunVerificationState extends State<RunVerification> {
  late final String _record = widget.record.encode();
  late Future<({VerifiedRun? run, bool signInRequired})> _submission;

  @override
  void initState() {
    super.initState();
    _submission = _submitForDisplay();
  }

  Future<({VerifiedRun? run, bool signInRequired})> _submitForDisplay() async {
    try {
      return (run: await _submit(), signInRequired: false);
    } on DailyApiError catch (error) {
      return (run: null, signInRequired: error.status == 401);
    }
  }

  Future<VerifiedRun> _submit() async {
    final active = widget.attempt;
    if (active != null && widget.api.accountId != active.owner) throw const DailyApiError(status: 401);
    try {
      final run = await widget.api.submit(widget.date, _record, attemptId: active?.attempt.id);
      await _clear(active);
      return run;
    } on DailyApiError catch (error) {
      if (active == null || error.code != 'attempt_already_verified') rethrow;
      if (await widget.api.findAttempt(widget.date) case DailyAttempt(:final id, result: final result?)
          when id == active.attempt.id) {
        await _clear(active);
        return result;
      }
      rethrow;
    }
  }

  Future<void> _clear(ActiveAttempt? active) async {
    try {
      await active?.clear();
    } on AttemptStorageError {
      // A later attempt to submit the retained record is idempotent.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final submission = _submission;
    Widget show(Widget feedback, {VerifiedRun? run}) => widget.contentBuilder?.call(run, feedback) ?? feedback;

    return FutureBuilder<({VerifiedRun? run, bool signInRequired})>(
      future: submission,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return show(_StatusMessage(l10n.resultSubmitting));
        }
        final verified = snapshot.data?.run;
        if (snapshot.data?.signInRequired ?? false) {
          return show(
            Column(
              children: [
                _StatusMessage(l10n.resultSignInRequired),
                TextButton(onPressed: widget.onSignIn, child: Text(l10n.authLogin)),
              ],
            ),
          );
        }
        if (verified == null) {
          return show(
            Column(
              children: [
                _StatusMessage(l10n.resultSubmissionError),
                TextButton(
                  onPressed: () {
                    if (_submission != submission) return;
                    final retry = _submitForDisplay();
                    setState(() {
                      _submission = retry;
                    });
                  },
                  child: Text(l10n.resultSubmissionRetry),
                ),
              ],
            ),
          );
        }
        return show(
          Column(
            children: [
              _StatusMessage(l10n.resultVerifiedScore(verified.score)),
              if (widget.attempt != null && verified.status == RunStatus.dead)
                GravePublication(
                  key: ValueKey(verified.id),
                  api: widget.api,
                  date: widget.date,
                  floor: verified.depth,
                  runId: verified.id,
                ),
              if (widget.attempt != null)
                OutlinedButton(
                  onPressed: () => ReplayPage.open(context, widget.api, widget.date, verified.id),
                  child: Text(l10n.replayOpen),
                ),
              const SizedBox(height: 20),
              DailyLeaderboard(api: widget.api, date: widget.date, runId: verified.id),
            ],
          ),
          run: verified,
        );
      },
    );
  }
}

class _StatusMessage extends StatelessWidget {
  const _StatusMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(liveRegion: true, child: Text(message, textAlign: .center));
}
