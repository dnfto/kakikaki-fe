import 'package:flutter/material.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';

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

  void _open({required bool inquiries}) {
    final client = _client;
    if (client == null || client.auth.currentUser?.id != _accountId) return;
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => inquiries
            ? AdminMemberPage.inquiries(client: client)
            : AdminMemberPage(client: client),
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
                () => _open(inquiries: false),
              ),
              const SizedBox(height: 8),
              widget.buildButton(
                context.l10n.admin_inquiry_check,
                () => _open(inquiries: true),
              ),
            ],
          ),
        );
      },
    );
  }
}
