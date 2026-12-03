import 'package:flutter/material.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminMemberEntry extends StatefulWidget {
  const AdminMemberEntry({super.key, required this.buildButton});

  final Widget Function(String label, VoidCallback onPressed) buildButton;

  @override
  State<AdminMemberEntry> createState() => _AdminMemberEntryState();
}

class _AdminMemberEntryState extends State<AdminMemberEntry> {
  late final _client = SupabaseUtils.getClientOrNull();
  late final _accountId = _client?.auth.currentUser?.id;
  late final _isAdmin = _checkRole();

  Future<bool> _checkRole() async {
    final client = _client;
    if (client == null || _accountId == null) return false;
    return AdminMemberRepository(client).isAdmin();
  }

  void _open(Widget Function(SupabaseClient) buildPage) {
    final client = _client;
    if (client == null || client.auth.currentUser?.id != _accountId) return;
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => buildPage(client),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdmin,
      builder: (context, snapshot) {
        if (snapshot.data != true ||
            _client?.auth.currentUser?.id != _accountId) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.buildButton(
                context.l10n.admin_member_select,
                () => _open((client) => AdminMemberPage(client: client)),
              ),
              const SizedBox(height: 8),
              widget.buildButton(
                context.l10n.admin_inquiry_check,
                () => _open(
                    (client) => AdminMemberPage.inquiries(client: client)),
              ),
              const SizedBox(height: 8),
              widget.buildButton(
                context.l10n.admin_ai_diagnostics,
                () => _open(
                  (client) => AdminMemberPage.aiDiagnostics(client: client),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
