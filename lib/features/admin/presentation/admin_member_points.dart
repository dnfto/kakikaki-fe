part of 'admin_member_page.dart';

class _AdminPointGrantDialogue extends StatefulWidget {
  const _AdminPointGrantDialogue({
    required this.repository,
    required this.member,
    required this.isCurrentAdmin,
  });

  final AdminMemberRepository repository;
  final _MemberView member;
  final bool Function() isCurrentAdmin;

  @override
  State<_AdminPointGrantDialogue> createState() =>
      _AdminPointGrantDialogueState();
}

class _AdminPointGrantDialogueState extends State<_AdminPointGrantDialogue> {
  static const _maxAmount = 1000000;
  static const _maxReasonLength = 500;

  late Future<int> _balance =
      widget.repository.memberPoints(widget.member.id, widget.member.purpose);
  String _amount = '';
  String _reason = '';
  String? _requestId;
  String? _grantError;
  bool _isGranting = false;

  int? get _validAmount {
    final amount = int.tryParse(_amount);
    if (amount == null || amount < 1 || amount > _maxAmount) return null;
    return amount;
  }

  bool get _hasValidReason =>
      _reason.isNotEmpty && _reason.runes.length <= _maxReasonLength;

  void _reloadBalance() {
    final balance =
        widget.repository.memberPoints(widget.member.id, widget.member.purpose);
    setState(() {
      _balance = balance;
    });
  }

  Future<void> _grant() async {
    final amount = _validAmount;
    if (_isGranting ||
        amount == null ||
        !_hasValidReason ||
        !widget.isCurrentAdmin()) {
      return;
    }
    FocusScope.of(context).unfocus();
    final requestId = _requestId ?? newRequestId();
    setState(() {
      _requestId = requestId;
      _isGranting = true;
      _grantError = null;
    });
    try {
      final balance = await widget.repository.grantMemberPoints(
        widget.member.id,
        amount: amount,
        reason: _reason,
        requestId: requestId,
      );
      if (mounted && widget.isCurrentAdmin()) {
        Navigator.of(context).pop(balance);
      }
    } catch (error) {
      if (!mounted || !widget.isCurrentAdmin()) return;
      final message = _adminErrorMessage(
          context, error, context.l10n.admin_points_grant_failed);
      setState(() => _grantError = message);
    } finally {
      if (mounted) setState(() => _isGranting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final format = NumberFormat.decimalPattern(l10n.localeName);
    return UnsavedChangesScope(
      hasUnsavedChanges:
          widget.isCurrentAdmin() && (_amount.isNotEmpty || _reason.isNotEmpty),
      isSaving: _isGranting,
      child: FutureBuilder<int>(
        future: _balance,
        builder: (context, snapshot) {
          final canGrant = widget.isCurrentAdmin();
          final loaded = snapshot.connectionState == ConnectionState.done &&
              snapshot.hasData;
          return CommonFormDialogue(
            title: l10n.admin_points_grant,
            submitLabel: _grantError == null
                ? l10n.admin_points_grant
                : l10n.action_retry,
            onCancel: () => Navigator.maybePop(context),
            isSubmitting: _isGranting,
            onSubmit: canGrant &&
                    loaded &&
                    !_isGranting &&
                    _validAmount != null &&
                    _hasValidReason
                ? _grant
                : null,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l10n.admin_points_recipient(widget.member.displayName),
                    style: context.h6_700Style),
                const SizedBox(height: 12),
                if (!canGrant)
                  Text(l10n.admin_list_auth_failed)
                else if (snapshot.hasError)
                  _AdminRetry(
                    message: _adminErrorMessage(
                        context, snapshot.error, l10n.admin_points_load_failed),
                    onRetry: _reloadBalance,
                  )
                else if (!loaded)
                  const Center(child: DefaultCircularProgressIndicator())
                else ...[
                  Text(l10n.admin_points_balance, style: context.h7_400Style),
                  const SizedBox(height: 4),
                  Text('🪙 ${format.format(snapshot.data!)}',
                      style: context.h4_700Style),
                  const SizedBox(height: 16),
                  CommonTextFormField(
                    label: Text(l10n.admin_points_amount),
                    hintText: '1–${format.format(_maxAmount)}',
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    maxLength: 7,
                    readOnly: _requestId != null,
                    onChanged: (value) => setState(() => _amount = value),
                  ),
                  const SizedBox(height: 12),
                  CommonTextFormField(
                    label: Text(l10n.admin_points_reason),
                    maxLines: 3,
                    maxLength: _maxReasonLength,
                    readOnly: _requestId != null,
                    onChanged: (value) =>
                        setState(() => _reason = value.trim()),
                  ),
                  if (_grantError case final message?) ...[
                    const SizedBox(height: 12),
                    Text(message,
                        style: context.h7_400Style
                            .copyWith(color: context.palette.error)),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}
