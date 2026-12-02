import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:kakikaki/app/widget/input/inline_search_field.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/pagination/app_paging_controller.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminMemberPage extends StatefulWidget {
  const AdminMemberPage({super.key, required this.client})
      : showInquiries = false;
  const AdminMemberPage.inquiries({super.key, required this.client})
      : showInquiries = true;
  final SupabaseClient client;
  final bool showInquiries;

  @override
  State<AdminMemberPage> createState() => _AdminMemberPageState();
}

class _AdminMemberPageState extends State<AdminMemberPage> {
  late final _repository = AdminMemberRepository(widget.client);
  late final String? _adminId;
  Timer? _searchDelay;
  Future<bool>? _authentication;
  String _searchTerm = '';

  @override
  void initState() {
    super.initState();
    _adminId = widget.client.auth.currentUser?.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _authenticate();
    });
  }

  @override
  void dispose() {
    _searchDelay?.cancel();
    super.dispose();
  }

  void _search(String value) {
    _searchDelay?.cancel();
    final term = value.trim();
    if (term == _searchTerm) return;
    _searchDelay = Timer(const Duration(milliseconds: 300), () {
      setState(() => _searchTerm = term);
    });
  }

  void _authenticate() {
    final authentication = _verifyMfa();
    setState(() {
      _authentication = authentication;
    });
  }

  Future<bool> _verifyMfa() async {
    if (!await _repository.isAdmin() || !mounted) return false;
    final mfa = widget.client.auth.mfa;
    if (mfa.getAuthenticatorAssuranceLevel().currentLevel ==
        AuthenticatorAssuranceLevels.aal2) {
      return true;
    }
    final factors = await mfa.listFactors();
    if (!mounted || widget.client.auth.currentUser?.id != _adminId) {
      return false;
    }
    final enrollment =
        factors.totp.isEmpty ? await mfa.enroll(issuer: 'Kakikaki') : null;
    if (!mounted || widget.client.auth.currentUser?.id != _adminId) {
      return false;
    }
    final factorId = enrollment?.id ?? factors.totp.first.id;
    final l10n = context.l10n;
    final code = await _requestText(
      context,
      title: l10n.admin_mfa,
      label: l10n.admin_mfa_code,
      instructions: enrollment == null ? null : l10n.admin_mfa_setup,
      setupKey: enrollment?.totp?.secret,
      setupQr: enrollment?.totp?.qrCode,
      numeric: true,
    );
    if (widget.client.auth.currentUser?.id != _adminId) return false;
    if (code == null) {
      if (enrollment != null) await mfa.unenroll(factorId);
      return false;
    }
    try {
      await mfa.challengeAndVerify(factorId: factorId, code: code);
      return true;
    } catch (_) {
      if (enrollment != null) await mfa.unenroll(factorId);
      rethrow;
    }
  }

  Future<void> _openMember(Map<String, dynamic> member) async {
    final l10n = context.l10n;
    final purpose = await _requestText(context,
        title: l10n.admin_read_purpose, label: l10n.admin_read_purpose);
    if (!mounted ||
        purpose == null ||
        widget.client.auth.currentUser?.id != _adminId) {
      return;
    }
    final name = (member['nickname'] as String?)?.trim();
    final displayName = name == null || name.isEmpty
        ? (member['email'] as String? ?? l10n.custom_default_nickname)
        : name;
    final title = l10n.admin_member_viewing(displayName);
    final memberId = member['id'] as String;

    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: _memberAppBar(context, title),
        body: ListView(children: [
          for (final (section, label, icon) in [
            ('diaries', l10n.admin_diaries, Icons.edit_note),
            ('inquiries', l10n.admin_inquiries, Icons.chat_bubble_outline),
            ('folders', l10n.admin_study, Icons.folder_outlined),
            (
              'notifications',
              l10n.admin_notifications,
              Icons.notifications_outlined
            ),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => section == 'notifications'
                  ? _showEntry(context, title, memberId, section, purpose)
                  : _showEntries(context, title, memberId, section, purpose),
            ),
        ]),
      ),
    ));
  }

  AppBar _memberAppBar(BuildContext context, String title) {
    return AppBar(
      title: Text(title),
      actions: [
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
          onPressed: () {
            final selectionRoute = ModalRoute.of(this.context);
            final navigator = Navigator.of(context);
            navigator.popUntil((route) => route == selectionRoute);
            navigator.pop();
          },
        ),
      ],
    );
  }

  void _showEntries(
    BuildContext context,
    String title,
    String memberId,
    String section,
    String purpose, {
    String? folder,
  }) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: _memberAppBar(context, title),
        body: Column(children: [
          if (section == 'folders')
            ListTile(
              leading: const Icon(Icons.folder_off_outlined),
              title: Text(context.l10n.admin_unfiled),
              onTap: () => _showEntries(
                  context, title, memberId, 'study_items', purpose),
            ),
          Expanded(
            child: _PagedEntries(
              load: (offset) => _repository.entries(
                  memberId, section, purpose, offset, folder),
              tile: (context, row) {
                final label = row['label'] as String?;
                final date = _dateLabel(context, row['recorded_at']);
                return ListTile(
                  leading: Icon(section == 'folders'
                      ? Icons.folder_outlined
                      : Icons.article_outlined),
                  title: Text(section == 'inquiries'
                      ? _statusLabel(context, label)
                      : label ?? date ?? context.l10n.admin_unknown),
                  subtitle: Text([
                    if (label != null && date != null) date,
                    if (row['status'] != null)
                      _statusLabel(context, row['status']),
                  ].join(' · ')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    final id = row['id'] as String;
                    if (section == 'folders') {
                      _showEntries(
                          context, title, memberId, 'study_items', purpose,
                          folder: id);
                    } else {
                      _showEntry(context, title, memberId, section, purpose,
                          item: id);
                    }
                  },
                );
              },
            ),
          ),
        ]),
      ),
    ));
  }

  void _showEntry(
    BuildContext context,
    String title,
    String memberId,
    String section,
    String purpose, {
    String? item,
  }) {
    final detail = _repository.detail(memberId, section, purpose, item);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: _memberAppBar(context, title),
        body: FutureBuilder(
          future: detail,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(child: Text(context.l10n.error_generic));
            }
            if (!snapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final row = snapshot.data!;
            final l10n = context.l10n;
            final fields = switch (section) {
              'diaries' => [
                  (l10n.admin_original, row['content']),
                  (l10n.admin_corrected, row['corrected_content']),
                  (l10n.feedback, _feedbackText(row['feedback'])),
                ],
              'inquiries' => [
                  (l10n.admin_category, _statusLabel(context, row['category'])),
                  (
                    l10n.admin_status,
                    _statusLabel(
                      context,
                      (row['reply'] as String?)?.trim().isNotEmpty == true
                          ? 'resolved'
                          : row['status'],
                    )
                  ),
                  (
                    l10n.admin_original,
                    [row['title'], row['content']]
                        .whereType<String>()
                        .join('\n')
                  ),
                  (l10n.inquiry_admin_reply, row['reply']),
                ],
              'study_items' => [
                  (l10n.admin_category, _statusLabel(context, row['type'])),
                  (
                    l10n.admin_study,
                    [row['word'], row['reading'], row['meaning']]
                        .whereType<String>()
                        .join('\n')
                  ),
                  (l10n.admin_status, _studyStatus(context, row['state'])),
                  (
                    l10n.admin_next_review,
                    _dateLabel(context, row['next_review'])
                  ),
                ],
              _ => [
                  (
                    l10n.admin_notifications,
                    _statusLabel(context, row['permission'])
                  ),
                  (l10n.admin_synced, _dateLabel(context, row['synced_at'])),
                ],
            };
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final (label, value) in fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label,
                            style: Theme.of(context).textTheme.titleSmall),
                        const SizedBox(height: 4),
                        SelectableText(value == null || value == ''
                            ? l10n.admin_unknown
                            : value.toString()),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.showInquiries
            ? l10n.my_page_inquiry
            : l10n.admin_member_select),
      ),
      floatingActionButton: widget.showInquiries
          ? null
          : CommonFloatingActionButton(
              icon: Icons.arrow_back,
              tooltip: l10n.admin_back_home,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
      body: FutureBuilder<bool>(
        future: _authentication,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.data != true) {
            return Center(
              child: CommonElevatedButton(
                isExpandedWidth: false,
                onPressed: _authenticate,
                text: snapshot.hasError ? l10n.admin_mfa_retry : l10n.admin_mfa,
              ),
            );
          }
          if (widget.showInquiries) {
            return _PagedEntries(
                load: _repository.inquiries, tile: _inquiryTile);
          }
          final searchTerm = _searchTerm;
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: InlineSearchField(
                hintText: l10n.admin_search,
                onChanged: _search,
              ),
            ),
            Expanded(
              child: _PagedEntries(
                key: ValueKey(searchTerm),
                load: (offset) => _repository.search(searchTerm, offset),
                tile: (context, row) => ListTile(
                  title: Text((row['nickname'] ??
                          row['email'] ??
                          l10n.custom_default_nickname)
                      .toString()),
                  subtitle: Text((row['email'] ?? row['id']).toString()),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _openMember(row),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _inquiryTile(BuildContext context, Map<String, dynamic> row) {
    final l10n = context.l10n;
    final member = row['nickname'] as String? ?? l10n.custom_default_nickname;
    return ListTile(
      title: Text('$member · ${_statusLabel(context, row['category'])}'),
      subtitle: Text([
        _statusLabel(context, row['status']),
        _dateLabel(context, row['recorded_at']),
      ].whereType<String>().join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () async {
        final purpose = await _requestText(context,
            title: l10n.admin_read_purpose, label: l10n.admin_read_purpose);
        if (!context.mounted ||
            purpose == null ||
            widget.client.auth.currentUser?.id != _adminId) {
          return;
        }
        _showEntry(context, l10n.admin_member_viewing(member),
            row['member_id'] as String, 'inquiries', purpose,
            item: row['id'] as String);
      },
    );
  }
}

class _PagedEntries extends StatefulWidget {
  const _PagedEntries({super.key, required this.load, required this.tile});
  final Future<List<Map<String, dynamic>>> Function(int) load;
  final Widget Function(BuildContext, Map<String, dynamic>) tile;

  @override
  State<_PagedEntries> createState() => _PagedEntriesState();
}

class _PagedEntriesState extends State<_PagedEntries> {
  static const _pageSize = 30;
  final _paging = AppPagingController<Map<String, dynamic>>(firstPageKey: 0);

  @override
  void initState() {
    super.initState();
    _paging.trigger(onLoadMore: _load);
  }

  @override
  void dispose() {
    _paging.dispose();
    super.dispose();
  }

  Future<void> _load(int offset) async {
    try {
      final rows = await widget.load(offset);
      if (!mounted) return;
      if (rows.length < _pageSize) {
        _paging.appendLastPage(rows);
      } else {
        _paging.appendPage(rows, offset + _pageSize);
      }
    } catch (error) {
      if (mounted) _paging.error = error;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PagedListView<int, Map<String, dynamic>>(
      padding: const EdgeInsets.only(bottom: 80),
      pagingController: _paging,
      builderDelegate: PagedChildBuilderDelegate(
        itemBuilder: (context, row, index) => widget.tile(context, row),
        noItemsFoundIndicatorBuilder: (context) =>
            Center(child: Text(context.l10n.admin_empty)),
        firstPageErrorIndicatorBuilder: _retry,
        newPageErrorIndicatorBuilder: _retry,
      ),
    );
  }

  Widget _retry(BuildContext context) {
    final l10n = context.l10n;
    final error = _paging.error;
    final code = error is PostgrestException ? error.code : null;
    final message = switch (code) {
      'PGRST202' || '42883' => l10n.admin_list_api_unavailable,
      '42501' || 'PGRST301' || 'PGRST303' => l10n.admin_list_auth_failed,
      _ => l10n.admin_list_load_failed,
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            CommonOutlinedButton(
              isExpandedWidth: false,
              label: l10n.action_retry,
              onPressed: _paging.retryLastFailedRequest,
            ),
          ],
        ),
      ),
    );
  }
}

Future<String?> _requestText(
  BuildContext context, {
  required String title,
  required String label,
  String? instructions,
  String? setupKey,
  String? setupQr,
  bool numeric = false,
}) {
  var input = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (instructions != null) Text(instructions),
          if (setupQr != null)
            SvgPicture.string(
              setupQr.replaceFirst('data:image/svg+xml;utf-8,', ''),
              height: 140,
              width: 140,
            ),
          if (setupKey != null) SelectableText(setupKey),
          CommonTextFormField(
            autofocus: setupKey == null,
            label: Text(label),
            autocorrect: !numeric,
            enableSuggestions: !numeric,
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            inputFormatters:
                numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
            maxLength: numeric ? 6 : 300,
            onChanged: (value) => refresh(() => input = value.trim()),
          ),
        ]),
        actions: [
          Row(
            children: [
              Expanded(
                child: CommonOutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  label: context.l10n.action_cancel,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CommonElevatedButton(
                  onPressed: (numeric ? input.length == 6 : input.isNotEmpty)
                      ? () => Navigator.pop(context, input)
                      : null,
                  text: context.l10n.action_confirm,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

String? _dateLabel(BuildContext context, Object? value) {
  final time = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (time == null) return null;
  final material = MaterialLocalizations.of(context);
  return '${material.formatMediumDate(time)} ${material.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
}

String _statusLabel(BuildContext context, Object? value) => switch (value) {
      'authorized' => context.l10n.admin_allowed,
      'denied' => context.l10n.admin_denied,
      'provisional' => context.l10n.admin_provisional,
      'notDetermined' => context.l10n.admin_notification_not_determined,
      null => context.l10n.admin_unknown,
      'pending' => context.l10n.admin_pending,
      'in_progress' || 'processing' => context.l10n.admin_processing,
      'resolved' => context.l10n.inquiry_status_answered,
      'completed' => context.l10n.admin_completed,
      'failed' => context.l10n.admin_failed,
      'word' => context.l10n.admin_word,
      'grammar' => context.l10n.admin_grammar,
      'bug' => context.l10n.inquiry_category_error,
      'feature_request' => context.l10n.inquiry_category_suggestion,
      'etc' => context.l10n.category_other,
      _ => value.toString(),
    };

String _studyStatus(BuildContext context, Object? value) => switch (value) {
      1 => context.l10n.admin_learning,
      2 => context.l10n.admin_review,
      3 => context.l10n.admin_relearning,
      _ => context.l10n.admin_unknown,
    };

String _feedbackText(Object? value) {
  if (value is! List) return '';
  return value
      .whereType<Map>()
      .map((note) => [
            [note['original'], note['corrected']]
                .whereType<String>()
                .join(' → '),
            if (note['reason'] is String) note['reason'],
          ].join('\n'))
      .join('\n\n');
}
