import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/view/common_floating_action_button.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:kakikaki/features/admin/presentation/admin_member_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminMemberEntry extends StatefulWidget {
  const AdminMemberEntry({super.key});

  @override
  State<AdminMemberEntry> createState() => _AdminMemberEntryState();
}

class _AdminMemberEntryState extends State<AdminMemberEntry> {
  late final _client = SupabaseUtils.getClientOrNull();
  late final _accountId = _client?.auth.currentUser?.id;
  late final _isAdmin = _checkRole();

  bool get _isCurrentAccount =>
      _accountId != null && _client?.auth.currentUser?.id == _accountId;

  Future<bool> _checkRole() async {
    final client = _client;
    if (client == null || _accountId == null) return false;
    return AdminMemberRepository(client).isAdmin();
  }

  void _open(Widget Function({required SupabaseClient client}) buildPage) {
    final client = _client;
    if (client == null || !_isCurrentAccount) return;
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => buildPage(client: client),
      ),
    );
  }

  Widget _menuItem(
    String emoji,
    String label,
    Widget Function({required SupabaseClient client}) buildPage,
  ) =>
      MenuItemButton(
        onPressed: () => _open(buildPage),
        leadingIcon: ExcludeSemantics(
          child: Text(emoji, style: const TextStyle(fontSize: 20)),
        ),
        child: Text(
          label,
          style: context.h6_500Style.copyWith(color: context.palette.onSurface),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdmin,
      builder: (context, snapshot) {
        if (snapshot.data != true || !_isCurrentAccount) {
          return const SizedBox.shrink();
        }
        final l10n = context.l10n;
        return MenuAnchor(
          consumeOutsideTap: true,
          alignmentOffset: const Offset(0, 8),
          style: MenuStyle(
            backgroundColor: WidgetStatePropertyAll(context.palette.surface),
            shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            )),
          ),
          menuChildren: [
            _menuItem('👥', l10n.admin_member_select, AdminMemberPage.new),
            _menuItem(
                '💬', l10n.admin_inquiry_check, AdminMemberPage.inquiries),
            _menuItem('🪙', l10n.admin_point_costs, AdminMemberPage.pointCosts),
            _menuItem(
                '🤖', l10n.admin_ai_diagnostics, AdminMemberPage.aiDiagnostics),
          ],
          builder: (context, controller, child) => CommonFloatingActionButton(
            tooltip: l10n.admin_menu,
            onPressed: () {
              if (controller.isOpen) {
                controller.close();
              } else if (_isCurrentAccount) {
                controller.open();
              }
            },
          ),
        );
      },
    );
  }
}
