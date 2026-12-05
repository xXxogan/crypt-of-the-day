import 'dart:async';

import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';

import '../../../core/network/daily_api.dart';
import '../../../l10n/l10n.dart';
import '../../result/presentation/pages/replay_page.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.api, required this.today});

  final DailyApi api;
  final DateTime today;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late final _owner = widget.api.accountId;
  late DateTime _month = _monthOf(widget.today);
  late DateTime _lastMonth = _month;
  DateTime? _firstMonth;
  MonthHistory? _history;
  bool _failed = false;
  int _request = 0;

  bool get _ownsHistory => _owner != null && widget.api.accountId == _owner;

  @override
  void initState() {
    super.initState();
    widget.api.account.addListener(_accountChanged);
    if (_ownsHistory) unawaited(_load(_month));
  }

  @override
  void dispose() {
    widget.api.account.removeListener(_accountChanged);
    super.dispose();
  }

  void _accountChanged() {
    if (_ownsHistory) {
      unawaited(_load(_month));
    } else {
      ++_request;
      setState(() {
        _history = null;
        _firstMonth = null;
        _lastMonth = _monthOf(widget.today);
      });
    }
  }

  Future<void> _load(DateTime month) async {
    final request = ++_request;
    setState(() {
      _month = month;
      _history = null;
      _failed = false;
    });
    try {
      final result = await widget.api.monthHistory(month);
      if (!mounted || request != _request || !_ownsHistory) return;
      setState(() {
        _history = result;
        _firstMonth = _monthOf(result.accountSince);
        _lastMonth = _monthOf(result.today);
      });
    } on DailyApiError {
      if (mounted && request == _request && _ownsHistory) setState(() => _failed = true);
    }
  }

  Future<void> _openResult(DateTime date, VerifiedRun run) async {
    if (!_ownsHistory) return;
    final watch = await showDialog<bool>(
      context: context,
      builder: (context) => ValueListenableBuilder<String?>(
        valueListenable: widget.api.account,
        builder: (context, account, _) {
          final l10n = context.l10n;
          return AlertDialog(
            title: Text(
              account == _owner ? MaterialLocalizations.of(context).formatFullDate(date) : l10n.calendarTitle,
            ),
            content: account == _owner
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text((run.status == RunStatus.escaped ? _DayMark.escaped : _DayMark.dead).label(l10n)),
                      Text(l10n.resultVerifiedScore(run.score)),
                      Text('${l10n.resultDepth} ${run.depth}'),
                      Text('${l10n.resultKills} ${run.kills}'),
                    ],
                  )
                : Text(l10n.calendarSignIn),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.graveClose)),
              if (account == _owner)
                FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(l10n.replayOpen)),
            ],
          );
        },
      ),
    );
    if (watch == true && mounted && _ownsHistory) await ReplayPage.open(context, widget.api, date, run.id);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final materials = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.calendarTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (!_ownsHistory)
                  Text(l10n.calendarSignIn, textAlign: TextAlign.center)
                else ...[
                  Row(
                    children: [
                      IconButton(
                        key: const ValueKey('calendar-previous'),
                        tooltip: l10n.calendarPrevious,
                        icon: const Icon(Icons.chevron_left),
                        onPressed: _firstMonth != null && _month.isAfter(_firstMonth!)
                            ? () => _load(DateTime.utc(_month.year, _month.month - 1))
                            : null,
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            materials.formatMonthYear(_month),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('calendar-next'),
                        tooltip: l10n.calendarNext,
                        icon: const Icon(Icons.chevron_right),
                        onPressed: _month.isBefore(_lastMonth)
                            ? () => _load(DateTime.utc(_month.year, _month.month + 1))
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_history case final history?) ...[
                    _MonthGrid(history: history, onOpen: _openResult),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 16,
                      runSpacing: 8,
                      children: [
                        for (final mark in _DayMark.values.where((mark) => mark != _DayMark.neutral))
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(mark.icon, color: mark.color, size: 16),
                              const SizedBox(width: 4),
                              Text(mark.label(l10n)),
                            ],
                          ),
                      ],
                    ),
                  ] else if (_failed) ...[
                    Text(l10n.calendarLoadError, textAlign: TextAlign.center),
                    TextButton(onPressed: () => _load(_month), child: Text(l10n.menuRetry)),
                  ] else
                    Semantics(liveRegion: true, child: Text(l10n.menuLoading, textAlign: TextAlign.center)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static DateTime _monthOf(DateTime date) => DateTime.utc(date.year, date.month);
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.history, required this.onOpen});

  final MonthHistory history;
  final void Function(DateTime, VerifiedRun) onOpen;

  @override
  Widget build(BuildContext context) {
    final locale = MaterialLocalizations.of(context);
    final firstColumn = locale.firstDayOfWeekIndex;
    final leadingDays = (history.month.weekday - firstColumn) % 7;
    final daysInMonth = DateTime.utc(history.month.year, history.month.month + 1, 0).day;
    return GridView(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 7,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
        mainAxisExtent: MediaQuery.textScalerOf(context).scale(24) + 20,
      ),
      children: [
        for (var index = 0; index < 7; index++) Center(child: Text(locale.narrowWeekdays[(firstColumn + index) % 7])),
        for (var i = 0; i < leadingDays; i++) const SizedBox.shrink(),
        for (var day = 1; day <= daysInMonth; day++)
          _cell(context, DateTime.utc(history.month.year, history.month.month, day)),
      ],
    );
  }

  Widget _cell(BuildContext context, DateTime date) {
    final run = history.attempts[date];
    final _DayMark mark;
    if (run != null) {
      mark = run.status == RunStatus.escaped ? _DayMark.escaped : _DayMark.dead;
    } else if (history.attempts.containsKey(date)) {
      mark = _DayMark.open;
    } else if (date == history.today) {
      mark = _DayMark.today;
    } else if (date.isBefore(history.today) && !date.isBefore(history.accountSince)) {
      mark = _DayMark.missed;
    } else {
      mark = _DayMark.neutral;
    }

    final colors = Theme.of(context).colorScheme;
    final color = mark.color ?? colors.onSurfaceVariant;
    final background = mark == _DayMark.neutral
        ? colors.surface
        : Color.alphaBlend(color.withAlpha(45), colors.surface);
    final locale = MaterialLocalizations.of(context);
    final content = ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(locale.formatDecimal(date.day), maxLines: 1, overflow: TextOverflow.clip),
          if (mark.icon case final icon?) Icon(icon, size: 12, color: color),
        ],
      ),
    );
    final dateKey = date.toIso8601String().substring(0, 10);
    final radius = BorderRadius.circular(8);
    return MergeSemantics(
      child: Semantics(
        key: ValueKey('calendar-day-$dateKey'),
        label: locale.formatFullDate(date),
        value: mark == _DayMark.neutral ? null : mark.label(context.l10n),
        child: run == null
            ? Container(
                decoration: BoxDecoration(color: background, borderRadius: radius),
                alignment: Alignment.center,
                child: content,
              )
            : TextButton(
                onPressed: () => onOpen(date, run),
                style: TextButton.styleFrom(
                  foregroundColor: color,
                  backgroundColor: background,
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(borderRadius: radius),
                ),
                child: content,
              ),
      ),
    );
  }
}

enum _DayMark {
  escaped(Icons.check, Color(0xFF81C99A)),
  dead(Icons.close, Color(0xFFF49A91)),
  missed(Icons.remove, Color(0xFFB2AEB1)),
  open(Icons.hourglass_empty, Color(0xFFE7B276)),
  today(Icons.today_outlined, Color(0xFFD8BCE8)),
  neutral(null, null);

  const _DayMark(this.icon, this.color);

  final IconData? icon;
  final Color? color;

  String label(AppLocalizations l10n) => switch (this) {
    escaped => l10n.resultLeaderboardEscaped,
    dead => l10n.resultLeaderboardDied,
    missed => l10n.calendarMissed,
    open => l10n.calendarIncomplete,
    today => l10n.calendarToday,
    neutral => '',
  };
}
