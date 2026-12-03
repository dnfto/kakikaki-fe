part of 'admin_member_page.dart';

class _AdminInquiryDetailPage extends StatefulWidget {
  const _AdminInquiryDetailPage({
    required this.repository,
    required this.inquiryId,
    required this.memberId,
    required this.memberName,
    required this.purpose,
    required this.isCurrentAdmin,
    required this.onReplyChanged,
    this.onViewMember,
  });

  final AdminMemberRepository repository;
  final String inquiryId;
  final String memberId;
  final String memberName;
  final String purpose;
  final bool Function() isCurrentAdmin;
  final Future<void> Function(BuildContext)? onViewMember;
  final VoidCallback onReplyChanged;

  @override
  State<_AdminInquiryDetailPage> createState() =>
      _AdminInquiryDetailPageState();
}

class _AdminInquiryDetailPageState extends State<_AdminInquiryDetailPage> {
  static const _maxReplyLength = 2000;
  static const _timeout = Duration(seconds: 15);
  final _reply = TextEditingController();
  final _replyFocus = FocusNode();
  final _replyEditor = GlobalKey();
  late Future<Map<String, dynamic>> _detail = _load();
  String? _savedReply;
  bool _composing = false;
  bool _sending = false;

  Future<Map<String, dynamic>> _load() => widget.repository
      .detail(widget.memberId, 'inquiries', widget.purpose, widget.inquiryId)
      .timeout(_timeout);

  void _reload() {
    final detail = _load();
    setState(() {
      _detail = detail;
    });
  }

  @override
  void dispose() {
    _replyFocus.dispose();
    _reply.dispose();
    super.dispose();
  }

  void _startReply() {
    setState(() => _composing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _replyFocus.requestFocus();
      final editor = _replyEditor.currentContext;
      if (editor != null) {
        unawaited(Scrollable.ensureVisible(editor,
            duration: const Duration(milliseconds: 250), alignment: 1));
      }
    });
  }

  Future<void> _sendReply() async {
    final reply = _reply.text.trim();
    if (_sending ||
        reply.isEmpty ||
        reply.runes.length > _maxReplyLength ||
        !widget.isCurrentAdmin()) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _sending = true);
    try {
      await widget.repository
          .replyToInquiry(widget.inquiryId, reply, purpose: widget.purpose);
      if (!widget.isCurrentAdmin()) return;
      widget.onReplyChanged();
      if (!mounted) return;
      setState(() => _savedReply = reply);
      _showMessage(context.l10n.admin_inquiry_reply_saved);
    } on PostgrestException catch (error) {
      if (!mounted || !widget.isCurrentAdmin()) return;
      if (error.code == '23505' &&
          error.message == 'inquiry_already_answered') {
        widget.onReplyChanged();
        _reload();
        _showMessage(context.l10n.admin_inquiry_reply_conflict);
      } else {
        _showMessage(_adminErrorMessage(
            context, error, context.l10n.admin_inquiry_reply_failed));
      }
    } catch (_) {
      if (mounted && widget.isCurrentAdmin()) {
        _showMessage(context.l10n.admin_inquiry_reply_failed);
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _showMessage(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scaffold = CommonScaffold(
      backgroundColor: Palette.gray10,
      resizeToAvoidBottomInset: true,
      appBar: DefaultCommonAppbar(
        title: l10n.admin_inquiries,
        subtitle: widget.onViewMember == null ? widget.memberName : null,
      ),
      body: FutureBuilder(
        future: _detail,
        builder: (context, snapshot) {
          if (!widget.isCurrentAdmin()) {
            return EmptyStateWidget(
              text: l10n.admin_list_auth_failed,
              icon: Icons.lock_outline,
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: DefaultCircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _AdminRetry(
              message: _adminErrorMessage(
                  context, snapshot.error, l10n.admin_list_load_failed),
              onRetry: _reload,
            );
          }
          final row = snapshot.data;
          if (row == null || row.isEmpty) {
            return EmptyStateWidget(
              text: l10n.admin_empty,
              icon: Icons.inbox_outlined,
            );
          }
          return _buildDetail(context, row);
        },
      ),
    );
    return UnsavedChangesScope(
      hasUnsavedChanges: _composing &&
          _savedReply == null &&
          _reply.text.trim().isNotEmpty &&
          widget.isCurrentAdmin(),
      isSaving: _sending,
      child: scaffold,
    );
  }

  Widget _buildDetail(BuildContext context, Map<String, dynamic> row) {
    final l10n = context.l10n;
    final reply = _savedReply ?? (row['reply'] as String?)?.trim();
    final answered = reply?.isNotEmpty == true;
    final input = _reply.text.trim();
    final tooLong = input.runes.length > _maxReplyLength;
    final viewMember = widget.onViewMember;
    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (viewMember != null)
                  _AdminListCard(
                    title: widget.memberName,
                    subtitle: l10n.admin_inquiry_view_member,
                    icon: Icons.person_outline,
                    onTap: () async {
                      await viewMember(context);
                      if (mounted && widget.isCurrentAdmin()) {
                        _reload();
                      }
                    },
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    CommonChip(label: _statusLabel(context, row['category'])),
                    CommonChip(
                      label: answered
                          ? l10n.inquiry_status_answered
                          : l10n.admin_inquiry_unanswered,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _AdminDetailCard(
                  label: l10n.admin_original,
                  value: [row['title'], row['content']]
                      .whereType<String>()
                      .where((text) => text.trim().isNotEmpty)
                      .join('\n\n'),
                ),
                if (answered)
                  _AdminDetailCard(
                      label: l10n.inquiry_admin_reply, value: reply)
                else if (_composing)
                  _AdminCard(
                    child: Padding(
                      key: _replyEditor,
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.inquiry_admin_reply,
                              style: context.h6_700Style),
                          const SizedBox(height: 8),
                          CommonTextFormField(
                            controller: _reply,
                            focusNode: _replyFocus,
                            hintText: l10n.admin_inquiry_reply_hint,
                            readOnly: _sending,
                            minLines: 4,
                            maxLines: 8,
                            maxLength: _maxReplyLength,
                            keyboardType: TextInputType.multiline,
                            textInputAction: TextInputAction.newline,
                            errorText: tooLong
                                ? l10n.admin_inquiry_reply_too_long
                                : null,
                            onChanged: (_) => setState(() {}),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (!answered)
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: CommonElevatedButton(
              text: _composing
                  ? l10n.admin_inquiry_reply_submit
                  : l10n.admin_inquiry_reply_start,
              isLoading: _sending,
              onPressed: !_composing
                  ? _startReply
                  : input.isEmpty || tooLong
                      ? null
                      : _sendReply,
            ),
          ),
      ],
    );
  }
}
