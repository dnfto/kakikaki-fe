import 'package:flutter/material.dart';
import 'package:kakikaki/app/service/auth_service.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminSignInDialog extends StatefulWidget {
  const AdminSignInDialog({super.key});

  @override
  State<AdminSignInDialog> createState() => _AdminSignInDialogState();
}

class _AdminSignInDialogState extends State<AdminSignInDialog> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _submitting = false;
  bool _rejected = false;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting ||
        _username.text.trim().isEmpty ||
        _password.text.isEmpty) {
      return;
    }
    setState(() {
      _submitting = true;
      _rejected = false;
    });

    try {
      final session = await AuthService.signInAdministrator(
        _username.text,
        _password.text,
      );
      if (!mounted) return;
      _password.clear();
      Navigator.of(context).pop<Session>(session);
    } catch (_) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _rejected = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return PopScope(
      canPop: !_submitting,
      child: AlertDialog(
        title: Text(l10n.auth_admin_sign_in),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _username,
              enabled: !_submitting,
              autofocus: true,
              autocorrect: false,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: l10n.auth_admin_username),
            ),
            TextField(
              controller: _password,
              enabled: !_submitting,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(labelText: l10n.auth_admin_password),
            ),
            if (_rejected) ...[
              const SizedBox(height: 12),
              Text(
                l10n.auth_admin_rejected,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _submitting ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.action_cancel),
          ),
          FilledButton(
            onPressed: _submitting ? null : _submit,
            child: _submitting
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.auth_admin_sign_in),
          ),
        ],
      ),
    );
  }
}
