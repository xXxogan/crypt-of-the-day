import 'dart:async';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../../../core/network/daily_api.dart';
import '../../../../l10n/l10n.dart';
import '../../../game/presentation/flame/crypt_game.dart';

class ReplayPage extends StatefulWidget {
  const ReplayPage({super.key, required this.api, required this.date, required this.runId});

  final DailyApi api;
  final DateTime date;
  final int runId;

  static Future<void> open(BuildContext context, DailyApi api, DateTime date, int runId) => Navigator.of(context)
      .push<void>(
        MaterialPageRoute(
          builder: (_) => ReplayPage(api: api, date: date, runId: runId),
        ),
      );

  @override
  State<ReplayPage> createState() => _ReplayPageState();
}

class _ReplayPageState extends State<ReplayPage> {
  late Future<DailyReplay> _request = widget.api.replay(widget.date, widget.runId);

  @override
  void didUpdateWidget(covariant ReplayPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.api != oldWidget.api || widget.date != oldWidget.date || widget.runId != oldWidget.runId) {
      _request = widget.api.replay(widget.date, widget.runId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.replayTitle)),
      body: SafeArea(
        child: FutureBuilder<DailyReplay>(
          future: _request,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.data case final replay?) return _Playback(key: ObjectKey(replay), replay: replay);
            final error = snapshot.error;
            final message = switch (error) {
              DailyApiError(code: 'replay_locked') => l10n.replayLocked,
              DailyApiError(code: 'replay_unavailable' || 'unknown_run') => l10n.replayInvalid,
              DailyApiError(status: 401) => l10n.resultSignInRequired,
              _ => l10n.replayLoadFailed,
            };
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: .center),
                  if (message == l10n.replayLoadFailed || message == l10n.replayLocked)
                    TextButton(
                      onPressed: () {
                        final request = widget.api.replay(widget.date, widget.runId);
                        setState(() {
                          _request = request;
                        });
                      },
                      child: Text(l10n.resultLeaderboardRetry),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Playback extends StatefulWidget {
  const _Playback({super.key, required this.replay});

  final DailyReplay replay;

  @override
  State<_Playback> createState() => _PlaybackState();
}

class _PlaybackState extends State<_Playback> {
  final _field = CryptGame(onAction: (_) {});
  late GameSession _session;
  Timer? _timer;
  bool _invalid = false;

  List<GameAction> get _actions => widget.replay.record.actions;
  bool get _finished => _session.state.turn == _actions.length;

  @override
  void initState() {
    super.initState();
    _reset();
  }

  void _reset() {
    _stop();
    final record = widget.replay.record;
    _session = GameSession.start(record.daySeed);
    _invalid = false;
    _field.show(_session.state, 0);
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _step() {
    setState(() {
      final result = _session.apply(_actions[_session.state.turn]);
      final state = _session.state;
      if (result is Rejected || (_finished ? !_matchesResult() : state.status != RunStatus.playing)) {
        _invalid = true;
      }
      if (_finished || _invalid) _stop();
      _field.show(state, state.turn);
    });
  }

  bool _matchesResult() {
    final result = widget.replay.run;
    final state = _session.state;
    final hash = _session.stateHash().toRadixString(16).padLeft(8, '0').toUpperCase();
    return state.status == result.status &&
        state.score == result.score &&
        state.floorNumber == result.depth &&
        state.killed.length == result.kills &&
        hash == result.stateHash;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playing = _timer != null;
    final canAdvance = !_finished && !_invalid;
    _field
      ..devicePixelRatio = MediaQuery.devicePixelRatioOf(context)
      ..reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Column(
      children: [
        Expanded(
          child: ExcludeFocus(
            child: IgnorePointer(child: GameWidget(game: _field, autofocus: false)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            mainAxisSize: .min,
            children: [
              Wrap(
                alignment: .center,
                spacing: 16,
                children: [
                  Text(l10n.hudDepth(_session.state.floorNumber)),
                  Text(l10n.replayTurn(_session.state.turn, _actions.length)),
                ],
              ),
              if (_invalid)
                Text(l10n.replayInvalid, textAlign: .center)
              else if (_finished)
                Text(l10n.resultVerifiedScore(_session.state.score)),
              Wrap(
                alignment: .center,
                spacing: 8,
                children: [
                  FilledButton(
                    onPressed: playing
                        ? () => setState(_stop)
                        : canAdvance
                        ? () =>
                              setState(() => _timer = Timer.periodic(const Duration(milliseconds: 125), (_) => _step()))
                        : null,
                    child: Text(playing ? l10n.replayPause : l10n.replayPlay),
                  ),
                  OutlinedButton(onPressed: canAdvance && !playing ? _step : null, child: Text(l10n.replayStep)),
                  TextButton(onPressed: () => setState(_reset), child: Text(l10n.replayRestart)),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
