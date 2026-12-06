import 'dart:async';

import 'package:auto_route/auto_route.dart';
import 'package:crypt_engine/crypt_engine.dart';
import 'package:flutter/material.dart';

import '../../../../app/router/app_router.dart';
import '../../../../core/network/daily_api.dart';
import '../../../../core/network/local_attempts.dart';
import '../../../../l10n/l10n.dart';
import '../../../account/presentation/delete_account_dialog.dart';
import '../../../account/presentation/password_change_page.dart';
import '../../../account/presentation/registration_page.dart';
import '../../../calendar/presentation/calendar_page.dart';
import '../../../result/presentation/pages/replay_archive_page.dart';
import '../../../result/presentation/pages/replay_page.dart';
import '../../../result/presentation/widgets/grave_publication.dart';
import '../../data/models/day_seed.dart';

class DailyRunAccess extends StatefulWidget {
  const DailyRunAccess({
    super.key,
    required this.api,
    required this.local,
    required this.day,
    required this.reloadDay,
    required this.refreshDay,
  });

  final DailyApi api;
  final LocalAttempts local;
  final DaySeed day;
  final Future<void> Function() reloadDay;
  final Future<bool> Function() refreshDay;

  @override
  State<DailyRunAccess> createState() => _DailyRunAccessState();
}

class _DailyRunAccessState extends State<DailyRunAccess> with WidgetsBindingObserver {
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _busy = true;
  bool? _wasCurrentRoute;
  bool _sessionUnavailable = false;
  _AccessProblem? _problem;
  String? _dataOwner;
  DailyAttempt? _attempt;
  List<DateTime> _previousDates = const [];
  final _previousResults = <DateTime, VerifiedRun>{};
  Timer? _dayRefreshTimer;
  late final _registrationPolicy = widget.api.registrationPolicy();
  Future<AccountDetails?>? _accountDetails;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDayRefresh();
    unawaited(_perform(_restore));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.isCurrentOf(context);
    final returning = _wasCurrentRoute == false && isCurrent == true;
    _wasCurrentRoute = isCurrent;
    if (returning) WidgetsBinding.instance.addPostFrameCallback((_) => _refreshVisibleMenu());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshVisibleMenu();
  }

  void _refreshVisibleMenu() {
    if (!mounted || _wasCurrentRoute != true || _busy) return;
    unawaited(
      _perform(() async {
        if (!await widget.refreshDay() && mounted) await _loadAttempt();
      }),
    );
  }

  void _scheduleDayRefresh() {
    final nextDay = widget.day.date.add(const Duration(days: 1));
    final untilMidnight = nextDay.difference(DateTime.timestamp());
    _dayRefreshTimer = Timer(untilMidnight > Duration.zero ? untilMidnight : const Duration(minutes: 1), () async {
      if (_wasCurrentRoute == true && !_busy) await widget.refreshDay();
      if (mounted) _scheduleDayRefresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dayRefreshTimer?.cancel();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _loadAttempt() async {
    final owner = widget.api.accountId;
    if (owner == null) return;
    final attempt = await widget.api.findAttempt(widget.day.date);
    final previous = await widget.local.previousDates(owner, widget.day.date);
    if (mounted && widget.api.accountId == owner) {
      if (_dataOwner != owner) _previousResults.clear();
      _accountDetails = _readAccountDetails();
      _dataOwner = owner;
      _attempt = attempt;
      _previousDates = previous;
    }
  }

  Future<AccountDetails?> _readAccountDetails() async {
    try {
      return await widget.api.accountDetails();
    } on DailyApiError {
      return null;
    }
  }

  Future<void> _restore() async {
    try {
      if (widget.api.accountId != null || await widget.api.restoreSession() != null) await _loadAttempt();
    } on DailyApiError {
      _sessionUnavailable = true;
      rethrow;
    }
  }

  Future<void> _perform(Future<void> Function() operation) async {
    setState(() {
      _busy = true;
      _problem = null;
      _sessionUnavailable = false;
    });
    try {
      await operation();
    } on MissingAttemptError {
      _problem = _AccessProblem.missing;
    } on AttemptStorageError {
      _problem = _AccessProblem.storage;
    } on DailyApiError catch (failure) {
      _problem = switch (failure.code) {
        'invalid_credentials' => _AccessProblem.credentials,
        'day_changed' => _AccessProblem.dayChanged,
        _ => _AccessProblem.network,
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    final username = _name.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _problem = _AccessProblem.credentials);
      return;
    }
    await _perform(() async {
      await widget.api.login(username, password);
      if (!mounted) return;
      _password.clear();
      await _loadAttempt();
    });
  }

  Future<void> _play(DateTime date) async {
    await _perform(() async {
      final api = widget.api;
      final owner = api.accountId;
      if (owner == null) throw const DailyApiError(status: 401);
      final local = widget.local;
      final isToday = date == widget.day.date;
      var attempt = await api.findAttempt(date);
      String? confirmedIntent;
      if (attempt?.result == null) {
        final intent = await local.intent(owner, date, create: isToday && attempt == null);
        if (intent != null) {
          if (!mounted || api.accountId != owner) return;
          try {
            final started = await api.startAttempt(date, intent);
            attempt = started.attempt;
            if (started.canInitialize) confirmedIntent = intent;
          } on DailyApiError catch (failure) {
            if (isToday || failure.code != 'day_changed') rethrow;
            await local.discardIntent(owner, date, intent);
            await _loadAttempt();
            _problem = _AccessProblem.notIssued;
            return;
          }
        }
      }
      if (attempt == null) {
        attempt = await api.findAttempt(date);
        if (attempt == null) throw const MissingAttemptError();
      }
      if (!mounted || api.accountId != owner) return;
      if (isToday) _attempt = attempt;
      if (attempt.result case final result?) {
        if (!isToday) _previousResults[date] = result;
        return;
      }
      final active = await local.open(owner, attempt, startKey: confirmedIntent);
      if (!mounted) return;
      // The game route is replaced by the result. Refresh when this menu becomes visible again.
      unawaited(context.router.push<void>(GameRoute(daySeed: attempt.seed, dayDate: attempt.date, attempt: active)));
    });
  }

  Future<void> _logout() => _perform(() async {
    await widget.api.logout();
    if (mounted) _resetAccountMenu();
  });

  void _resetAccountMenu() {
    _dataOwner = null;
    _accountDetails = null;
    _attempt = null;
    _previousDates = const [];
    _previousResults.clear();
    _name.clear();
    _password.clear();
  }

  Future<void> _changePassword(AccountDetails details) async {
    final result = await Navigator.of(context).push<PasswordChangeResult>(
      MaterialPageRoute(
        builder: (_) => PasswordChangePage(api: widget.api, emailHint: details.emailHint),
      ),
    );
    if (!mounted || result == null) return;
    setState(_resetAccountMenu);
    if (result == PasswordChangeResult.changed) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.l10n.passwordChangeSignIn)));
    }
  }

  Future<void> _deleteAccount(String owner) async {
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => DeleteAccountDialog(api: widget.api),
    );
    if (!mounted) return;
    if (deleted != true) {
      if (widget.api.accountId == null) setState(_resetAccountMenu);
      return;
    }
    setState(_resetAccountMenu);
    String? message;
    try {
      await widget.local.clearAccount(owner);
    } on AttemptStorageError {
      if (mounted) message = context.l10n.deleteAccountLocalWarning;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message ?? context.l10n.deleteAccountDone)));
    }
  }

  Future<void> _register(RegistrationPolicy policy) async {
    final email = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => RegistrationPage(api: widget.api, policy: policy),
      ),
    );
    if (mounted && email != null) {
      _name.text = email;
      _password.clear();
    }
  }

  Widget _graveButton(DateTime date, VerifiedRun run) => OutlinedButton(
    onPressed: _busy ? null : () => GravePublication.open(context, widget.api, date, run),
    child: Text(context.l10n.graveOpen),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final problem = switch (_problem) {
      _AccessProblem.credentials => l10n.authCredentialsError,
      _AccessProblem.missing => l10n.attemptMissing,
      _AccessProblem.storage => l10n.attemptStorageError,
      _AccessProblem.dayChanged => l10n.attemptDayChanged,
      _AccessProblem.notIssued => l10n.attemptNotIssued,
      _AccessProblem.network => l10n.authNetworkError,
      null => null,
    };
    final account = widget.api.accountId;
    final ownsMenuData = account == _dataOwner;
    final attempt = ownsMenuData ? _attempt : null;
    final result = attempt?.result;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (account != null) ...[
            if (result == null)
              FilledButton(
                onPressed: _busy ? null : () => _play(widget.day.date),
                child: Text(attempt == null ? l10n.menuStart : l10n.attemptResume),
              )
            else ...[
              Semantics(
                liveRegion: true,
                child: Text(l10n.resultVerifiedScore(result.score), textAlign: TextAlign.center),
              ),
              if (result.status == RunStatus.dead) _graveButton(widget.day.date, result),
              _replayButton(widget.day.date, result),
            ],
            for (final date in ownsMenuData ? _previousDates : const <DateTime>[])
              if (_previousResults[date] case final verified?) ...[
                Text(
                  l10n.attemptPreviousScore(MaterialLocalizations.of(context).formatCompactDate(date), verified.score),
                  textAlign: TextAlign.center,
                ),
                if (verified.status == RunStatus.dead) _graveButton(date, verified),
                _replayButton(date, verified),
              ] else
                OutlinedButton(
                  onPressed: _busy ? null : () => _play(date),
                  child: Text(l10n.attemptPrevious(MaterialLocalizations.of(context).formatCompactDate(date))),
                ),
            if (_problem == _AccessProblem.dayChanged)
              TextButton(onPressed: _busy ? null : widget.reloadDay, child: Text(l10n.menuRetry)),
            TextButton(
              onPressed: _busy
                  ? null
                  : () =>
                        Navigator.of(context)
                            .push<void>(MaterialPageRoute(builder: (_) => ReplayArchivePage(api: widget.api))),
              child: Text(l10n.replayArchive),
            ),
            TextButton(
              key: const ValueKey('calendar-open'),
              onPressed: _busy
                  ? null
                  : () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => CalendarPage(api: widget.api, today: widget.day.date),
                      ),
                    ),
              child: Text(l10n.calendarTitle),
            ),
            if (ownsMenuData)
              FutureBuilder<AccountDetails?>(
                key: ValueKey(account),
                future: _accountDetails,
                builder: (context, snapshot) {
                  final details = snapshot.data;
                  if (details == null || !details.emailVerified || !details.passwordChangeEnabled) {
                    return const SizedBox.shrink();
                  }
                  return TextButton(
                    onPressed: _busy ? null : () => _changePassword(details),
                    child: Text(l10n.passwordChangeTitle),
                  );
                },
              ),
            TextButton(onPressed: _busy ? null : _logout, child: Text(l10n.authLogout)),
            TextButton(
              key: const ValueKey('account-delete-open'),
              onPressed: _busy ? null : () => _deleteAccount(account),
              child: Text(l10n.deleteAccountTitle),
            ),
          ] else if (!_busy && _sessionUnavailable)
            FilledButton(onPressed: () => _perform(_restore), child: Text(l10n.menuRetry))
          else if (!_busy || _name.text.isNotEmpty) ...[
            AutofillGroup(
              child: Column(
                children: [
                  TextField(
                    key: const ValueKey('auth-username'),
                    controller: _name,
                    enabled: !_busy,
                    autofillHints: const [AutofillHints.username],
                    decoration: InputDecoration(labelText: l10n.authUsername),
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('auth-password'),
                    controller: _password,
                    enabled: !_busy,
                    autofillHints: const [AutofillHints.password],
                    obscureText: true,
                    decoration: InputDecoration(labelText: l10n.authPassword),
                    onSubmitted: _busy ? null : (_) => _login(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _busy ? null : _login, child: Text(l10n.authLogin)),
            FutureBuilder<RegistrationPolicy?>(
              future: _registrationPolicy,
              builder: (context, snapshot) => switch (snapshot.data) {
                final policy? => TextButton(
                  key: const ValueKey('registration-open'),
                  onPressed: _busy ? null : () => _register(policy),
                  child: Text(l10n.registrationTitle),
                ),
                _ => const SizedBox.shrink(),
              },
            ),
          ],
          if (_busy || problem != null) ...[
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(_busy ? l10n.menuLoading : problem!, textAlign: TextAlign.center)),
          ],
        ],
      ),
    );
  }

  Widget _replayButton(DateTime date, VerifiedRun run) => OutlinedButton(
    onPressed: _busy ? null : () => ReplayPage.open(context, widget.api, date, run.id),
    child: Text(context.l10n.replayOpen),
  );
}

enum _AccessProblem { credentials, network, missing, storage, dayChanged, notIssued }
