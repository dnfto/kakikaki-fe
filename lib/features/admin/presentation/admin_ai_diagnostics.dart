part of 'admin_member_page.dart';

class _AdminAiDiagnosticCard extends StatelessWidget {
  const _AdminAiDiagnosticCard({required this.row, required this.onTap});

  final Map<String, dynamic> row;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final labels = _diagnosticLabels(context, row);
    return _AdminListCard(
      title: labels.title,
      icon: Icons.receipt_long_outlined,
      subtitle: labels.summary,
      onTap: onTap,
    );
  }
}

({String title, String summary, String details}) _diagnosticLabels(
  BuildContext context,
  Map<String, dynamic> row,
) {
  final l10n = context.l10n;
  final platform = switch (row['platform']) {
    'ios' => 'iOS',
    'ios_simulator' => 'iOS Simulator',
    'android' => 'Android',
    'macos' => 'macOS',
    _ => l10n.admin_unknown,
  };
  final phase = switch (row['phase']) {
    'availability' => l10n.admin_ai_diagnostics_availability,
    'download' => l10n.admin_ai_diagnostics_download,
    'correction' => l10n.admin_ai_diagnostics_correction,
    'save' => l10n.admin_ai_diagnostics_save,
    _ => l10n.admin_unknown,
  };
  final code = row['code'] as String?;
  final status = switch (code) {
    'model_not_ready' => l10n.admin_ai_diagnostics_model_not_ready,
    'simulator_unavailable' => l10n.admin_ai_diagnostics_simulator_unavailable,
    _ => null,
  };
  final sdkCode = row['sdk_code'] as int?;
  final underlyingCode = row['underlying_code'] as int?;
  final osMajor = row['os_major'] as int?;
  final osMinor = row['os_minor'] as int?;
  final appBuild = row['app_build'] as int?;
  final elapsedMs = row['elapsed_ms'] as int?;
  final locale = l10n.localeName;
  final formattedDate = _diagnosticDate(context, row['recorded_at']);
  final codes = [
    if (sdkCode != null) 'SDK $sdkCode',
    if (underlyingCode != null)
      '${l10n.admin_ai_diagnostics_underlying_code} $underlyingCode',
  ];
  final versions = [
    if (osMajor != null) 'OS $osMajor${osMinor == null ? '' : '.$osMinor'}',
    if (appBuild != null) '${l10n.admin_ai_diagnostics_app_build} $appBuild',
    if (elapsedMs != null)
      '${NumberFormat.decimalPattern(locale).format(elapsedMs)} ms',
  ];

  return (
    title: '$platform · $phase',
    summary: [
      if (status != null) status,
      '${l10n.admin_ai_diagnostics_received_at} $formattedDate',
    ].join('\n'),
    details: [
      if (code != null) code,
      if (codes.isNotEmpty) codes.join(' · '),
      if (versions.isNotEmpty) versions.join(' · '),
    ].join('\n'),
  );
}

String _diagnosticDate(BuildContext context, Object? value) {
  final date = value is String ? DateTime.tryParse(value)?.toLocal() : null;
  return date == null
      ? context.l10n.admin_unknown
      : DateFormat.yMd(context.l10n.localeName).add_Hms().format(date);
}

class _AdminAiDiagnosticDetailPage extends StatefulWidget {
  const _AdminAiDiagnosticDetailPage({
    required this.row,
    required this.repository,
    required this.authChanges,
    required this.canView,
  });

  final Map<String, dynamic> row;
  final AdminMemberRepository repository;
  final Stream<AuthState> authChanges;
  final bool Function() canView;

  @override
  State<_AdminAiDiagnosticDetailPage> createState() =>
      _AdminAiDiagnosticDetailPageState();
}

class _AdminAiDiagnosticDetailPageState
    extends State<_AdminAiDiagnosticDetailPage> {
  final _notesSection = ExpansibleController();
  late final StreamSubscription<AuthState> _authChanges;
  bool _accessRevoked = false;
  bool _analyzing = false;
  int _notesRevision = 0;

  bool get _canView => mounted && !_accessRevoked && widget.canView();
  int get _diagnosticId => widget.row['id'] as int;

  @override
  void initState() {
    super.initState();
    _authChanges = widget.authChanges.listen((_) {
      if (mounted && !_accessRevoked && !widget.canView()) {
        setState(() => _accessRevoked = true);
      }
    });
  }

  @override
  void dispose() {
    unawaited(_authChanges.cancel());
    _notesSection.dispose();
    super.dispose();
  }

  Future<void> _analyze() async {
    if (!_canView || _analyzing) return;
    final l10n = context.l10n;
    setState(() => _analyzing = true);
    AdminDiagnosticAnalysis? analysis;
    String? failure;
    try {
      analysis = await const AdminDiagnosticAi().analyze(
        widget.row,
        languageCode: l10n.localeName,
      );
    } catch (error) {
      failure = switch (error) {
        AdminDiagnosticAiFailure.unavailable =>
          l10n.admin_ai_diagnostics_analysis_unavailable,
        AdminDiagnosticAiFailure.bridgeUnavailable =>
          l10n.admin_ai_diagnostics_analysis_bridge_unavailable,
        AdminDiagnosticAiFailure.unsupportedLanguage =>
          l10n.admin_ai_diagnostics_analysis_unsupported_language,
        AdminDiagnosticAiFailure.modelNotReady =>
          l10n.admin_ai_diagnostics_analysis_preparing,
        AdminDiagnosticAiFailure.disabled =>
          l10n.admin_ai_diagnostics_analysis_disabled,
        AdminDiagnosticAiFailure.busy =>
          l10n.admin_ai_diagnostics_analysis_busy,
        AdminDiagnosticAiFailure.invalidResponse =>
          l10n.admin_ai_diagnostics_analysis_invalid_response,
        AdminDiagnosticAiFailure.rejected =>
          l10n.admin_ai_diagnostics_analysis_rejected,
        _ => l10n.admin_ai_diagnostics_analysis_failed,
      };
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
    if (!mounted || !_canView || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final result = analysis;
    if (result == null) {
      await CommonDialogue.showOneChoiceDialogue(
        context: context,
        title: l10n.admin_ai_diagnostics_analyze,
        content: failure ?? l10n.admin_ai_diagnostics_analysis_failed,
        onElevatedButtonPressed: () {},
      );
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AdminDiagnosticAnalysisDialog(
        authChanges: widget.authChanges,
        canView: () => _canView,
        analysis: result,
        save: (requestId) => widget.repository.addAiDiagnosticNote(
          _diagnosticId,
          likelyCause: result.likelyCause,
          recommendedFix: result.recommendedFix,
          requestId: requestId,
        ),
      ),
    );
    if (!_canView || saved != true) return;
    setState(() => _notesRevision++);
    _notesSection.expand();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = _diagnosticLabels(context, widget.row);
    return CommonScaffold(
      backgroundColor: Palette.gray10,
      appBar: DefaultCommonAppbar(title: l10n.admin_ai_diagnostics_detail),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _canView
          ? CommonElevatedIconButton(
              isExpandedWidth: false,
              isLoading: _analyzing,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(_analyzing
                  ? l10n.admin_ai_diagnostics_analyzing
                  : l10n.admin_ai_diagnostics_analyze),
              onPressed: _analyze,
              height: 54,
              borderRadius: BorderRadius.circular(27),
            )
          : null,
      body: !_canView
          ? EmptyStateWidget(
              text: l10n.admin_list_auth_failed,
              icon: Icons.lock_outline,
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
              children: [
                _AdminDetailCard(label: labels.title, value: labels.summary),
                _AdminCard(
                  child: ExpansionTile(
                    title: Text(l10n.admin_ai_diagnostics_error_details),
                    leading: const Icon(Icons.receipt_long_outlined),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    expandedAlignment: AlignmentDirectional.centerStart,
                    children: [
                      SelectableText(
                        labels.details.isEmpty
                            ? l10n.admin_unknown
                            : labels.details,
                        style: context.h7_400Style,
                      ),
                    ],
                  ),
                ),
                _AdminCard(
                  child: ExpansionTile(
                    controller: _notesSection,
                    title: Text(l10n.admin_ai_diagnostics_notes),
                    leading: const Icon(Icons.sticky_note_2_outlined),
                    shape: const Border(),
                    collapsedShape: const Border(),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    children: [
                      _AdminDiagnosticNotes(
                        key: ValueKey(_notesRevision),
                        load: (cursor) => widget.repository.aiDiagnosticNotes(
                          _diagnosticId,
                          beforeId: cursor,
                        ),
                        canView: () => _canView,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _AdminDiagnosticNotes extends StatefulWidget {
  const _AdminDiagnosticNotes({
    super.key,
    required this.load,
    required this.canView,
  });

  final Future<List<Map<String, dynamic>>> Function(int?) load;
  final bool Function() canView;

  @override
  State<_AdminDiagnosticNotes> createState() => _AdminDiagnosticNotesState();
}

class _AdminDiagnosticNotesState extends State<_AdminDiagnosticNotes> {
  final List<Map<String, dynamic>> _notes = [];
  bool _loading = false;
  bool _hasMore = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (_loading || !_hasMore || !widget.canView()) return;
    setState(() {
      _error = null;
      _loading = true;
    });
    try {
      final notes = await widget.load(
        _notes.isEmpty ? null : _notes.last['id'] as int,
      );
      if (!mounted || !widget.canView()) return;
      setState(() {
        _notes.addAll(notes);
        _hasMore =
            notes.length == AdminMemberRepository.aiDiagnosticNotesPageSize;
      });
    } catch (error) {
      if (mounted && widget.canView()) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final note in _notes) ...[
          Text(_diagnosticDate(context, note['created_at']),
              style: context.h7_400Style.copyWith(
                color: context.palette.onSurfaceVariant,
              )),
          const SizedBox(height: 8),
          _AdminDiagnosticAnalysisContent(
            likelyCause: note['likely_cause'] as String,
            recommendedFix: note['recommended_fix'] as String,
          ),
          const Divider(height: 24),
        ],
        if (_error != null)
          _AdminRetry(
            message: _adminErrorMessage(
                context, _error, l10n.admin_list_load_failed),
            onRetry: _load,
          )
        else if (_loading)
          const Center(child: DefaultCircularProgressIndicator())
        else if (_notes.isEmpty)
          Text(l10n.admin_ai_diagnostics_notes_empty,
              style: context.h7_400Style)
        else if (_hasMore)
          CommonTextButton(
            text: l10n.admin_ai_diagnostics_notes_more,
            onPressed: _load,
          ),
      ],
    );
  }
}

class _AdminDiagnosticAnalysisDialog extends StatefulWidget {
  const _AdminDiagnosticAnalysisDialog({
    required this.authChanges,
    required this.canView,
    required this.analysis,
    required this.save,
  });

  final Stream<AuthState> authChanges;
  final bool Function() canView;
  final AdminDiagnosticAnalysis analysis;
  final Future<void> Function(String requestId) save;

  @override
  State<_AdminDiagnosticAnalysisDialog> createState() =>
      _AdminDiagnosticAnalysisDialogState();
}

class _AdminDiagnosticAnalysisDialogState
    extends State<_AdminDiagnosticAnalysisDialog> {
  late final String _requestId = newRequestId();
  Object? _error;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving || !widget.canView()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(_requestId);
      if (mounted &&
          widget.canView() &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted && widget.canView()) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return StreamBuilder<AuthState>(
      stream: widget.authChanges,
      builder: (context, _) {
        if (!widget.canView()) {
          return CommonDialogue(
            content: l10n.admin_list_auth_failed,
            onElevatedButtonPressed: () {},
          );
        }
        return PopScope(
          canPop: !_saving,
          child: CommonFormDialogue(
            title: l10n.admin_ai_diagnostics_analysis_title,
            submitLabel: l10n.admin_ai_diagnostics_add_note,
            isSubmitting: _saving,
            onSubmit: _saving ? null : _save,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.admin_ai_diagnostics_analysis_estimate,
                  style: context.h7_400Style.copyWith(
                    color: context.palette.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                _AdminDiagnosticAnalysisContent(
                  likelyCause: widget.analysis.likelyCause,
                  recommendedFix: widget.analysis.recommendedFix,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _adminErrorMessage(
                      context,
                      _error,
                      l10n.admin_ai_diagnostics_note_save_failed,
                    ),
                    style: TextStyle(color: context.palette.error),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AdminDiagnosticAnalysisContent extends StatelessWidget {
  const _AdminDiagnosticAnalysisContent({
    required this.likelyCause,
    required this.recommendedFix,
  });

  final String likelyCause;
  final String recommendedFix;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.admin_ai_diagnostics_likely_cause,
            style: context.h6_700Style),
        const SizedBox(height: 4),
        SelectableText(likelyCause, style: context.h7_400Style),
        const SizedBox(height: 12),
        Text(l10n.admin_ai_diagnostics_recommended_fix,
            style: context.h6_700Style),
        const SizedBox(height: 4),
        SelectableText(recommendedFix, style: context.h7_400Style),
      ],
    );
  }
}
