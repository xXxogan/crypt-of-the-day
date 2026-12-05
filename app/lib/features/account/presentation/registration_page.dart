import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/daily_api.dart';
import '../../../l10n/l10n.dart';

class RegistrationPage extends StatefulWidget {
  const RegistrationPage({super.key, required this.api, required this.policy, this.openPolicy});

  final DailyApi api;
  final RegistrationPolicy policy;
  final Future<bool> Function(Uri)? openPolicy;

  @override
  State<RegistrationPage> createState() => _RegistrationPageState();
}

class _RegistrationPageState extends State<RegistrationPage> {
  final _email = TextEditingController();
  final _nickname = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  late RegistrationPolicy _policy = widget.policy;
  RegistrationChallenge? _challenge;
  Timer? _timer;
  int _resendAfter = 0;
  bool _busy = false;
  bool _consent = false;
  bool _offerSignIn = false;
  String? _error;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _nickname.dispose();
    _password.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on DailyApiError catch (error) {
      if (!mounted) return;
      if (error.code == 'policy_changed') {
        _consent = false;
        _challenge = null;
        _offerSignIn = false;
        _code.clear();
        try {
          final policy = await widget.api.registrationPolicy();
          if (!mounted) return;
          if (policy != null) _policy = policy;
        } on DailyApiError {
          // The next submission will still require the server's current policy.
        }
      }
      if (!mounted) return;
      if (error.retryAfter case final seconds? when seconds > 0) _setResendAfter(seconds);
      _error = error.code;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _start() async {
    if (!_consent) {
      setState(() => _error = 'consent_required');
      return;
    }
    await _perform(() async {
      final challenge = await widget.api.startRegistration(
        _email.text.trim(),
        _password.text,
        _policy.version,
        consent: _consent,
        nickname: _nickname.text,
      );
      if (!mounted) return;
      _password.clear();
      _showChallenge(challenge);
    });
  }

  Future<void> _resend(RegistrationChallenge challenge) => _perform(() async {
    try {
      final updated = await widget.api.resendRegistration(challenge.id);
      if (mounted) _showChallenge(updated);
    } on DailyApiError catch (error) {
      if (!mounted || error.code != 'invalid_code' && error.code != 'challenge_expired') rethrow;
      _challenge = null;
      _code.clear();
      _error = 'challenge_expired';
    }
  });

  Future<void> _confirm(RegistrationChallenge challenge) => _perform(() async {
    if (_code.text.length != 6) {
      _error = 'invalid_code';
      return;
    }
    try {
      await widget.api.confirmRegistration(challenge.id, _code.text);
    } on DailyApiError catch (error) {
      if (mounted && (error.status == null || error.code == 'invalid_code')) _offerSignIn = true;
      rethrow;
    }
    if (mounted) Navigator.of(context).pop(_email.text.trim());
  });

  Future<void> _openDocument(Uri uri, String title) async {
    bool opened;
    try {
      opened = await (widget.openPolicy ?? launchUrl)(uri);
    } on PlatformException {
      opened = false;
    }
    if (!opened && mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: SelectableText(uri.toString()),
          actions: [TextButton(onPressed: Navigator.of(context).pop, child: Text(context.l10n.graveClose))],
        ),
      );
    }
  }

  void _showChallenge(RegistrationChallenge challenge) {
    _challenge = challenge;
    _offerSignIn = false;
    _code.clear();
    _setResendAfter(challenge.resendAfter);
    if (!challenge.delivered) _error = 'delivery_retry';
  }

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
      'consent_required' => l10n.registrationConsentRequired,
      'policy_changed' => l10n.registrationPolicyChanged,
      'invalid_email' => l10n.registrationEmailInvalid,
      'invalid_nickname' => l10n.registrationNicknameInvalid,
      'invalid_password' => l10n.registrationPasswordInvalid,
      'invalid_code' => l10n.registrationCodeInvalid,
      'challenge_expired' => l10n.registrationCodeExpired,
      'code_attempts_exhausted' => l10n.registrationCodeExhausted,
      'registration_disabled' => l10n.registrationUnavailable,
      'delivery_retry' => l10n.registrationDeliveryRetry,
      'mail_rate_limited' => l10n.registrationRateLimited,
      _ => l10n.authNetworkError,
    };
    return Scaffold(
      appBar: AppBar(title: Text(l10n.registrationTitle)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                if (challenge == null) ...[
                  AutofillGroup(
                    child: Column(
                      children: [
                        TextField(
                          key: const ValueKey('registration-email'),
                          controller: _email,
                          enabled: !_busy,
                          keyboardType: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          decoration: InputDecoration(labelText: l10n.registrationEmail),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('registration-nickname'),
                          controller: _nickname,
                          enabled: !_busy,
                          decoration: InputDecoration(labelText: l10n.registrationNickname),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          key: const ValueKey('registration-password'),
                          controller: _password,
                          enabled: !_busy,
                          obscureText: true,
                          autofillHints: const [AutofillHints.newPassword],
                          decoration: InputDecoration(labelText: l10n.authPassword),
                        ),
                      ],
                    ),
                  ),
                  CheckboxListTile(
                    key: const ValueKey('registration-consent'),
                    contentPadding: EdgeInsets.zero,
                    value: _consent,
                    onChanged: _busy ? null : (value) => setState(() => _consent = value ?? false),
                    title: Text(l10n.registrationConsent),
                  ),
                  TextButton(
                    key: const ValueKey('registration-policy'),
                    onPressed: () => _openDocument(_policy.url, l10n.registrationPolicy),
                    child: Text(l10n.registrationPolicy),
                  ),
                  TextButton(
                    key: const ValueKey('registration-consent-document'),
                    onPressed: () =>
                        _openDocument(_policy.url.resolve('/legal/consent.html'), l10n.registrationConsentDocument),
                    child: Text(l10n.registrationConsentDocument),
                  ),
                  FilledButton(
                    key: const ValueKey('registration-send'),
                    onPressed: _busy || _resendAfter > 0 ? null : _start,
                    child: Text(l10n.registrationSend),
                  ),
                ] else ...[
                  Text(l10n.registrationCodeHint),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('registration-code'),
                    controller: _code,
                    enabled: !_busy,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    decoration: InputDecoration(labelText: l10n.registrationCode),
                    onSubmitted: _busy ? null : (_) => _confirm(challenge),
                  ),
                  FilledButton(
                    key: const ValueKey('registration-confirm'),
                    onPressed: _busy ? null : () => _confirm(challenge),
                    child: Text(l10n.registrationConfirm),
                  ),
                  TextButton(
                    key: const ValueKey('registration-resend'),
                    onPressed: _busy || _resendAfter > 0 ? null : () => _resend(challenge),
                    child: Text(l10n.registrationResend),
                  ),
                ],
                if (_resendAfter > 0) Text(l10n.registrationResendIn(_resendAfter), textAlign: TextAlign.center),
                if (_busy || error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(_busy ? l10n.menuLoading : error!, textAlign: TextAlign.center),
                  ),
                if (_offerSignIn) ...[
                  Text(l10n.registrationSignInHint, textAlign: TextAlign.center),
                  TextButton(
                    key: const ValueKey('registration-sign-in'),
                    onPressed: _busy ? null : () => Navigator.of(context).pop(_email.text.trim()),
                    child: Text(l10n.authLogin),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
