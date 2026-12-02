import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AdminMemberPage extends StatefulWidget {
  const AdminMemberPage({super.key, required this.client});
  final SupabaseClient client;

  @override
  State<AdminMemberPage> createState() => _AdminMemberPageState();
}

class _AdminMemberPageState extends State<AdminMemberPage> {
  late final _repository = AdminMemberRepository(widget.client);
  late final String? _adminId;
  final _query = TextEditingController();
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
    _query.dispose();
    super.dispose();
  }

  void _authenticate() => setState(() => _authentication = _verifyMfa());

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
        appBar: AppBar(title: Text(title)),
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
        appBar: AppBar(title: Text(title)),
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
                  title: Text(label ?? date ?? context.l10n.admin_unknown),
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
        appBar: AppBar(title: Text(title)),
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
                  (l10n.admin_category, row['category']),
                  (l10n.admin_status, _statusLabel(context, row['status'])),
                  (
                    l10n.admin_original,
                    [row['title'], row['content']]
                        .whereType<String>()
                        .join('\n')
                  ),
                  (l10n.inquiry_admin_reply, row['reply']),
                ],
              'study_items' => [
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
      appBar: AppBar(title: Text(l10n.admin_member_select)),
      body: FutureBuilder<bool>(
        future: _authentication,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.data != true) {
            return Center(
                child: FilledButton(
              onPressed: _authenticate,
              child: Text(
                  snapshot.hasError ? l10n.admin_mfa_retry : l10n.admin_mfa),
            ));
          }
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextField(
                controller: _query,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: l10n.admin_search,
                  suffixIcon: IconButton(
                    tooltip: l10n.admin_search,
                    icon: const Icon(Icons.search),
                    onPressed: () =>
                        setState(() => _searchTerm = _query.text.trim()),
                  ),
                ),
                onSubmitted: (value) =>
                    setState(() => _searchTerm = value.trim()),
              ),
            ),
            if (_searchTerm.length >= 2)
              Expanded(
                child: _PagedEntries(
                  key: ValueKey(_searchTerm),
                  load: (offset) => _repository.search(_searchTerm, offset),
                  tile: (context, row) => ListTile(
                    title: Text((row['nickname'] ??
                            row['email'] ??
                            l10n.custom_default_nickname)
                        .toString()),
                    subtitle: row['email'] == null
                        ? null
                        : Text(row['email'].toString()),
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
  int _offset = 0;
  late Future<List<Map<String, dynamic>>> _page = widget.load(_offset);

  void _move(int offset) => setState(() {
        _offset = offset;
        _page = widget.load(_offset);
      });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _page,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(child: Text(context.l10n.error_generic));
        }
        final rows = snapshot.data ?? const [];
        return ListView(
          children: [
            if (_offset != 0)
              ListTile(
                leading: const Icon(Icons.chevron_left),
                title: Text(context.l10n.admin_previous),
                onTap: () => _move(_offset - _pageSize),
              ),
            if (rows.isEmpty) ListTile(title: Text(context.l10n.admin_empty)),
            for (final row in rows) widget.tile(context, row),
            if (rows.length == _pageSize)
              ListTile(
                trailing: const Icon(Icons.chevron_right),
                title: Text(context.l10n.admin_next),
                onTap: () => _move(_offset + _pageSize),
              ),
          ],
        );
      },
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
          TextField(
            autofocus: setupKey == null,
            decoration: InputDecoration(labelText: label),
            keyboardType: numeric ? TextInputType.number : TextInputType.text,
            inputFormatters:
                numeric ? [FilteringTextInputFormatter.digitsOnly] : null,
            maxLength: numeric ? 6 : 300,
            onChanged: (value) => refresh(() => input = value.trim()),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l10n.action_cancel)),
          FilledButton(
            onPressed: (numeric ? input.length == 6 : input.isNotEmpty)
                ? () => Navigator.pop(context, input)
                : null,
            child: Text(context.l10n.action_confirm),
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
      'notDetermined' || null => context.l10n.admin_unknown,
      'pending' => context.l10n.admin_pending,
      'in_progress' || 'processing' => context.l10n.admin_processing,
      'resolved' || 'completed' => context.l10n.admin_completed,
      'failed' => context.l10n.admin_failed,
      'word' => context.l10n.admin_word,
      'grammar' => context.l10n.admin_grammar,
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
