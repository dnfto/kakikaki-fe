part of 'common_dialogue.dart';

/// Confirms user-initiated back navigation from an editor.
class UnsavedChangesScope extends StatefulWidget {
  const UnsavedChangesScope({
    super.key,
    required bool hasUnsavedChanges,
    this.isSaving = false,
    required this.child,
  }) : _confirmOnBack = hasUnsavedChanges;

  const UnsavedChangesScope.confirmOnBack({
    super.key,
    this.isSaving = false,
    required this.child,
  }) : _confirmOnBack = true;

  final bool _confirmOnBack;
  final bool isSaving;
  final Widget child;

  @override
  State<UnsavedChangesScope> createState() => _UnsavedChangesScopeState();
}

class _UnsavedChangesScopeState extends State<UnsavedChangesScope> {
  bool _confirming = false;

  Future<void> _onPop(bool didPop, Object? result) async {
    if (didPop || widget.isSaving || !widget._confirmOnBack || _confirming) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;

    _confirming = true;
    try {
      FocusScope.of(context).unfocus();
      final confirmed =
          await CommonDialogue.showBackConfirmationDialog(context: context);
      if (confirmed == true && mounted && route.isCurrent && !widget.isSaving) {
        Navigator.of(context).pop(result);
      }
    } finally {
      _confirming = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
        canPop: !widget._confirmOnBack && !widget.isSaving,
        onPopInvokedWithResult: _onPop,
        child: widget.child,
      );
}
