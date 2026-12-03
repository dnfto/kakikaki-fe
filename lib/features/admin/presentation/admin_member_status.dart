part of 'admin_member_page.dart';

class _MemberStatusCard extends StatefulWidget {
  const _MemberStatusCard({
    required this.repository,
    required this.member,
    required this.canUpdate,
    required this.isCurrentAdmin,
  });

  final AdminMemberRepository repository;
  final _MemberView member;
  final bool canUpdate;
  final bool Function() isCurrentAdmin;

  @override
  State<_MemberStatusCard> createState() => _MemberStatusCardState();
}

class _MemberStatusCardState extends State<_MemberStatusCard> {
  late Future<bool> _status = _loadStatus();
  bool _saving = false;

  Future<bool> _loadStatus() =>
      widget.repository.memberIsActive(widget.member.id, widget.member.purpose);

  void _reloadStatus() {
    final status = _loadStatus();
    setState(() {
      _status = status;
    });
  }

  Future<void> _confirmChange(bool active) async {
    if (_saving || !widget.canUpdate || !widget.isCurrentAdmin()) return;
    final l10n = context.l10n;
    final action =
        active ? l10n.admin_member_activate : l10n.admin_member_deactivate;
    final confirmed = await CommonDialogue.showTwoChoiceConfirmDialogue(
      context: context,
      title: action,
      content: active
          ? l10n.admin_member_activate_confirm
          : l10n.admin_member_deactivate_confirm,
      elevatedButtonText: action,
    );
    if (!mounted || confirmed != true || !widget.isCurrentAdmin()) return;

    setState(() => _saving = true);
    try {
      await widget.repository.setMemberActive(
        widget.member.id,
        active: active,
        purpose: widget.member.purpose,
      );
      if (!mounted || !widget.isCurrentAdmin()) return;
      final status = Future.value(active);
      setState(() {
        _status = status;
      });
    } catch (error) {
      if (!mounted || !widget.isCurrentAdmin()) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_adminErrorMessage(
            context, error, l10n.admin_member_status_update_failed)),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _AdminCard(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.admin_member_account_status, style: context.h6_700Style),
            const SizedBox(height: 8),
            FutureBuilder<bool>(
              future: _status,
              builder: (context, snapshot) {
                if (!widget.isCurrentAdmin()) {
                  return Text(l10n.admin_list_auth_failed);
                }
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(
                      child: DefaultCircularProgressIndicator());
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return _AdminRetry(
                    message: _adminErrorMessage(context, snapshot.error,
                        l10n.admin_member_status_load_failed),
                    onRetry: _reloadStatus,
                  );
                }
                final active = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CommonChip(
                        label: active
                            ? l10n.admin_member_active
                            : l10n.admin_member_inactive),
                    if (widget.canUpdate) ...[
                      const SizedBox(height: 12),
                      CommonOutlinedButton(
                        label: active
                            ? l10n.admin_member_deactivate
                            : l10n.admin_member_activate,
                        isLoading: _saving,
                        foregroundColor: active ? context.palette.error : null,
                        onPressed: () => _confirmChange(!active),
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
