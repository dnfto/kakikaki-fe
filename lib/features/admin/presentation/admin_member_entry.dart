import 'package:flutter/material.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';

class AdminMemberEntry extends StatefulWidget {
  const AdminMemberEntry({super.key});

  @override
  State<AdminMemberEntry> createState() => _AdminMemberEntryState();
}

class _AdminMemberEntryState extends State<AdminMemberEntry> {
  late final _client = SupabaseUtils.getClientOrNull();
  late final Future<bool>? _isAdmin =
      _client == null ? null : AdminMemberRepository(_client).isAdmin();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _isAdmin,
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: OutlinedButton.icon(
            onPressed: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute<void>(
                builder: (_) => AdminMemberPage(client: _client!),
              ),
            ),
            icon: const Icon(Icons.manage_accounts_outlined),
            label: Text(context.l10n.admin_member_select),
          ),
        );
      },
    );
  }
}
