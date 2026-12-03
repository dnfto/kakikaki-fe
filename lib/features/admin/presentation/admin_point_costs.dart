part of 'admin_member_page.dart';

class _AdminPointCostsEditor extends StatefulWidget {
  const _AdminPointCostsEditor({
    required this.repository,
    required this.canEdit,
  });

  final AdminMemberRepository repository;
  final bool Function() canEdit;

  @override
  State<_AdminPointCostsEditor> createState() => _AdminPointCostsEditorState();
}

class _AdminPointCostsEditorState extends State<_AdminPointCostsEditor> {
  late Future<AdminPointCosts> _costs = widget.repository.getPointCosts();
  final _cost = TextEditingController();
  final _reason = TextEditingController();
  bool _saving = false;
  bool _stale = false;
  Object? _saveError;

  @override
  void dispose() {
    _cost.dispose();
    _reason.dispose();
    super.dispose();
  }

  int? get _validCost {
    final cost = int.tryParse(_cost.text, radix: 10);
    if (cost == null ||
        cost < AdminPointCosts.minOnlineFeedbackCost ||
        cost > AdminPointCosts.maxOnlineFeedbackCost) {
      return null;
    }
    return cost;
  }

  bool get _validReason =>
      _reason.text.trim().runes.length <= AdminPointCosts.maxChangeReasonLength;

  void _reload() {
    if (!widget.canEdit()) return;
    final costs = widget.repository.getPointCosts();
    setState(() {
      _costs = costs;
    });
  }

  Future<void> _save(AdminPointCosts current) async {
    final cost = _validCost;
    if (_saving ||
        cost == null ||
        cost == current.onlineFeedbackCost ||
        !_validReason ||
        !widget.canEdit()) {
      return;
    }

    FocusScope.of(context).unfocus();
    final reason = _reason.text.trim();
    setState(() {
      _saving = true;
      _stale = false;
      _saveError = null;
    });
    try {
      final updated = await widget.repository.setOnlineFeedbackCost(
        cost: cost,
        expectedVersion: current.version,
        reason: reason,
      );
      if (!mounted || !widget.canEdit()) return;
      _cost.clear();
      _reason.clear();
      setState(() {
        _costs = Future.value(updated);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.admin_point_costs_saved)),
      );
    } catch (error) {
      if (!mounted || !widget.canEdit()) return;
      setState(() {
        if (error is AdminPointCostConflict) {
          _stale = true;
          _costs = widget.repository.getPointCosts();
        } else {
          _saveError = error;
        }
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return UnsavedChangesScope(
      hasUnsavedChanges:
          _cost.text.isNotEmpty || _reason.text.trim().isNotEmpty,
      isSaving: _saving,
      child: FutureBuilder<AdminPointCosts>(
        future: _costs,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: DefaultCircularProgressIndicator());
          }
          final current = snapshot.data;
          if (current == null) {
            return _AdminRetry(
              message: _adminErrorMessage(
                context,
                snapshot.error,
                l10n.admin_point_costs_load_failed,
              ),
              onRetry: _reload,
            );
          }
          final format = NumberFormat.decimalPattern(l10n.localeName);
          final min = format.format(AdminPointCosts.minOnlineFeedbackCost);
          final max = format.format(AdminPointCosts.maxOnlineFeedbackCost);
          final cost = _validCost;
          final invalidCost = _cost.text.isNotEmpty && cost == null;
          final error = _saveError;
          return SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                _AdminDetailCard(
                  label: l10n.admin_point_costs_current,
                  value: '🪙 ${format.format(current.onlineFeedbackCost)}',
                ),
                _AdminCard(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        CommonTextFormField(
                          controller: _cost,
                          label: Text(l10n.admin_point_costs_new),
                          hintText: '$min–$max',
                          errorText: invalidCost ? '$min–$max' : null,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          maxLength: null,
                          enabled: !_saving,
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 12),
                        CommonTextFormField(
                          controller: _reason,
                          label: Text(l10n.admin_point_costs_reason),
                          maxLines: 3,
                          maxLength: AdminPointCosts.maxChangeReasonLength,
                          enabled: !_saving,
                          onChanged: (_) => setState(() {}),
                        ),
                        if (_stale || error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _stale
                                ? l10n.admin_point_costs_conflict
                                : _adminErrorMessage(context, error,
                                    l10n.admin_point_costs_save_failed),
                            style: context.h7_400Style
                                .copyWith(color: context.palette.error),
                          ),
                        ],
                        const SizedBox(height: 16),
                        CommonElevatedButton(
                          text: l10n.admin_point_costs_save,
                          isLoading: _saving,
                          onPressed: !_saving &&
                                  cost != null &&
                                  cost != current.onlineFeedbackCost &&
                                  _validReason
                              ? () => _save(current)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
