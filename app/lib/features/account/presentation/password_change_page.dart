import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/network/daily_api.dart';
import '../../../l10n/l10n.dart';

enum PasswordChangeResult { changed, needsSignIn }

class PasswordChangePage extends StatefulWidget {
  const PasswordChangePage({super.key, required this.api, this.emailHint});

  final DailyApi api;
  final String? emailHint;

  @override
  State<PasswordChangePage> createState() => _PasswordChangePageState();
}

class _PasswordChangePageState extends State<PasswordChangePage> {
  final _code = TextEditingController();
  final _password = TextEditingController();
  RegistrationChallenge? _challenge;
  Timer? _timer;
  int _resendAfter = 0;
  bool _busy = false;
  bool _confirmationUncertain = false;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _perform(Future<void> Function() action, {bool confirming = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on DailyApiError catch (error) {
      if (!mounted) return;
      if (error.status == 401 && widget.api.accountId == null) {
        Navigator.of(context).pop(PasswordChangeResult.needsSignIn);
        return;
      }
      if (error.retryAfter case final seconds? when seconds > 0) _setResendAfter(seconds);
      if (confirming && error.status == null) _confirmationUncertain = true;
      _error = error.code;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() => _perform(() async {
    final challenge = _challenge;
    RegistrationChallenge updated;
    try {
      updated = challenge == null
          ? await widget.api.startPasswordChange()
          : await widget.api.resendPasswordChange(challenge.id);
    } on DailyApiError catch (error) {
      // A stale request can no longer be resent. Offer a fresh request.
      if (mounted && challenge != null && (error.status == 410 || error.code == 'invalid_code')) {
        _challenge = null;
        _code.clear();
      }
      rethrow;
    }
    if (!mounted) return;
    _challenge = updated;
    _code.clear();
    _setResendAfter(updated.resendAfter);
    if (!updated.delivered) _error = 'delivery_retry';
  });

  Future<void> _confirm(RegistrationChallenge challenge) => _perform(() async {
    if (_code.text.length != 6) {
      _error = 'invalid_code';
      return;
    }
    final length = _password.text.runes.length;
    if (length < 8 || length > 1024) {
      _error = 'invalid_password';
      return;
    }
    await widget.api.confirmPasswordChange(challenge.id, _code.text, _password.text);
    if (mounted) Navigator.of(context).pop(PasswordChangeResult.changed);
  }, confirming: true);

  Future<void> _returnToLogin() => _perform(() async {
    await widget.api.logout();
    if (mounted) Navigator.of(context).pop(PasswordChangeResult.needsSignIn);
  });

  void _setResendAfter(int seconds) {
    _timer?.cancel();
    _resendAfter = seconds;
    if (seconds == 0) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _resendAfter = (seconds - timer.tick).clamp(0, seconds));
      if (_resendAfter == 0) timer.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final challenge = _challenge;
    final error = switch (_error) {
      null => null,
      'invalid_password' => l10n.registrationPasswordInvalid,
      'invalid_code' => l10n.registrationCodeInvalid,
      'challenge_expired' => l10n.registrationCodeExpired,
      'code_attempts_exhausted' => l10n.registrationCodeExhausted,
      'delivery_retry' => l10n.registrationDeliveryRetry,
      'mail_rate_limited' => l10n.registrationRateLimited,
      'email_required' || 'mail_unavailable' => l10n.passwordChangeUnavailable,
      _ => l10n.authNetworkError,
    };
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.passwordChangeTitle)),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  if (challenge == null) ...[
                    Text(switch (widget.emailHint) {
                      final address? => l10n.passwordChangeSendTo(address),
                      null => l10n.passwordChangeSendHint,
                    }),
                    FilledButton(
                      key: const ValueKey('password-change-send'),
                      onPressed: _busy || _resendAfter > 0 ? null : _send,
                      child: Text(l10n.registrationSend),
                    ),
                  ] else ...[
                    Text(l10n.registrationCodeHint),
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('password-change-code'),
                      controller: _code,
                      enabled: !_busy,
                      maxLength: 6,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      keyboardType: TextInputType.number,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      decoration: InputDecoration(labelText: l10n.registrationCode),
                    ),
                    TextField(
                      key: const ValueKey('password-change-new'),
                      controller: _password,
                      enabled: !_busy,
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      decoration: InputDecoration(labelText: l10n.passwordChangeNew),
                      onSubmitted: _busy ? null : (_) => _confirm(challenge),
                    ),
                    const SizedBox(height: 12),
                    Text(l10n.passwordChangeSignsOut),
                    FilledButton(
                      key: const ValueKey('password-change-confirm'),
                      onPressed: _busy ? null : () => _confirm(challenge),
                      child: Text(l10n.passwordChangeTitle),
                    ),
                    TextButton(
                      onPressed: _busy || _resendAfter > 0 ? null : _send,
                      child: Text(l10n.registrationResend),
                    ),
                  ],
                  if (_resendAfter > 0) Text(l10n.registrationResendIn(_resendAfter), textAlign: TextAlign.center),
                  if (_busy || error != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(_busy ? l10n.menuLoading : error!, textAlign: TextAlign.center),
                    ),
                  if (_confirmationUncertain) ...[
                    Text(l10n.passwordChangeUncertain),
                    TextButton(onPressed: _busy ? null : _returnToLogin, child: Text(l10n.authLogout)),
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
