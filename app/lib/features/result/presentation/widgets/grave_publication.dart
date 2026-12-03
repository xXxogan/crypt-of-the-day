import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/network/daily_api.dart';
import '../../../../l10n/l10n.dart';

class GravePublication extends StatefulWidget {
  const GravePublication({super.key, required this.api, required this.date, required this.floor, required this.runId});

  static Future<void> open(BuildContext context, DailyApi api, DateTime date, VerifiedRun run) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.l10n.graveOpen),
      scrollable: true,
      content: SizedBox(
        width: 290,
        child: GravePublication(api: api, date: date, floor: run.depth, runId: run.id),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.graveClose))],
    ),
  );

  final DailyApi api;
  final DateTime date;
  final int floor;
  final int runId;

  @override
  State<GravePublication> createState() => _GravePublicationState();
}

class _GravePublicationState extends State<GravePublication> {
  static final _controls = RegExp(r'[\x00-\x1f\x7f-\x9f\u2028\u2029]');
  final _message = TextEditingController();
  bool _eligible = false;
  bool _loading = true;
  bool _publishing = false;
  bool _loadFailed = false;
  bool _publishFailed = false;
  bool _invalid = false;
  DailyGrave? _published;

  @override
  void initState() {
    super.initState();
    unawaited(_loadStatus());
  }

  Future<void> _loadStatus() async {
    try {
      final status = await widget.api.graveStatus(widget.date, widget.floor, widget.runId);
      if (!mounted) return;
      setState(() {
        _eligible = status.canPublish;
        _published = status.grave;
      });
    } on DailyApiError {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _publish() async {
    if (_publishing) return;
    final message = _message.text;
    final length = message.trim().runes.length;
    if (length == 0 || length > 140 || _controls.hasMatch(message)) {
      setState(() => _invalid = true);
      return;
    }
    setState(() {
      _publishing = true;
      _publishFailed = false;
      _invalid = false;
    });
    try {
      final grave = await widget.api.publishGrave(widget.date, widget.floor, widget.runId, message);
      if (mounted) setState(() => _published = grave);
    } on DailyApiError catch (error) {
      if (!mounted) return;
      if (error.code == 'grave_already_published') {
        await _loadStatus();
      } else {
        setState(() {
          _invalid = error.code == 'invalid_message';
          _publishFailed = !_invalid;
        });
      }
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (_published case final grave?) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Semantics(
          liveRegion: true,
          child: Column(
            children: [
              Text(l10n.gravePublished),
              Text(grave.message, textAlign: .center),
            ],
          ),
        ),
      );
    }
    if (_loading) return const SizedBox.shrink();
    if (_loadFailed) {
      return Column(
        children: [
          Semantics(liveRegion: true, child: Text(l10n.graveLoadFailed)),
          TextButton(
            onPressed: () {
              setState(() {
                _loadFailed = false;
                _loading = true;
              });
              unawaited(_loadStatus());
            },
            child: Text(l10n.menuRetry),
          ),
        ],
      );
    }
    if (!_eligible) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(l10n.gravePositionUnavailable, textAlign: .center),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: .center,
        children: [
          TextField(
            controller: _message,
            enabled: !_publishing,
            textInputAction: .done,
            onSubmitted: (_) => unawaited(_publish()),
            onChanged: (_) {
              if (_invalid) setState(() => _invalid = false);
            },
            decoration: InputDecoration(
              labelText: l10n.graveMessage,
              helperText: l10n.graveMessageLimit,
              errorText: _invalid ? l10n.graveMessageInvalid : null,
            ),
          ),
          const SizedBox(height: 8),
          if (_publishFailed) Semantics(liveRegion: true, child: Text(l10n.gravePublishFailed, textAlign: .center)),
          OutlinedButton(
            onPressed: _publishing ? null : _publish,
            child: Text(_publishing ? l10n.gravePublishing : l10n.gravePublish),
          ),
        ],
      ),
    );
  }
}
