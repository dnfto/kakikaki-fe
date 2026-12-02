import 'package:flutter/material.dart';
import 'package:kakikaki/app/service/auth_service.dart';
import 'package:kakikaki/app/widget/widget.dart';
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
            CommonTextFormField(
              controller: _username,
              enabled: !_submitting,
              autofocus: true,
              autocorrect: false,
              textCapitalization: TextCapitalization.none,
              maxLength: null,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              label: Text(l10n.auth_admin_username),
            ),
            const SizedBox(height: 12),
            CommonTextFormField(
              controller: _password,
              enabled: !_submitting,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              maxLength: null,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _submit(),
              label: Text(l10n.auth_admin_password),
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
          Row(
            children: [
              Expanded(
                child: CommonOutlinedButton(
                  label: l10n.action_cancel,
                  onPressed:
                      _submitting ? null : () => Navigator.of(context).pop(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CommonElevatedButton(
                  text: l10n.auth_admin_sign_in,
                  isLoading: _submitting,
                  onPressed: _submit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
