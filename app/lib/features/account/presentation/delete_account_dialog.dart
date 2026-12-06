import 'package:flutter/material.dart';

import '../../../core/network/daily_api.dart';
import '../../../l10n/l10n.dart';

class DeleteAccountDialog extends StatefulWidget {
  const DeleteAccountDialog({super.key, required this.api});

  final DailyApi api;

  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    if (_busy) return;
    if (_password.text.isEmpty) {
      setState(() => _error = context.l10n.deleteAccountPasswordError);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.deleteAccount(_password.text);
      if (mounted) Navigator.of(context).pop(true);
    } on DailyApiError catch (error) {
      if (!mounted) return;
      final l10n = context.l10n;
      setState(() {
        _busy = false;
        _error = switch (error.code) {
          'invalid_password' => l10n.deleteAccountPasswordError,
          'login_rate_limited' => l10n.deleteAccountRateLimit,
          _ => l10n.authNetworkError,
        };
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(l10n.deleteAccountTitle),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.deleteAccountWarning),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('account-delete-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              decoration: InputDecoration(labelText: l10n.authPassword),
            ),
            if (_busy || _error != null) Semantics(liveRegion: true, child: Text(_busy ? l10n.menuLoading : _error!)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            key: const ValueKey('account-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
            onPressed: _busy ? null : _delete,
            child: Text(l10n.deleteAccountTitle),
          ),
        ],
      ),
    );
  }
}
