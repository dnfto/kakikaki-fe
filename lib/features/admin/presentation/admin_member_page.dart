import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:infinite_scroll_pagination/infinite_scroll_pagination.dart';
import 'package:intl/intl.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/input/inline_search_field.dart';
import 'package:kakikaki/app/widget/view/empty_state_widget.dart';
import 'package:kakikaki/app/widget/widget.dart';
import 'package:kakikaki/core/base/pagination/app_paging_controller.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/core/utils/request_id.dart';
import 'package:kakikaki/features/admin/data/admin_diagnostic_ai.dart';
import 'package:kakikaki/features/admin/data/admin_member_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'admin_inquiry_detail_page.dart';
part 'admin_ai_diagnostics.dart';
part 'admin_member_points.dart';
part 'admin_member_status.dart';
part 'admin_point_costs.dart';

class AdminMemberPage extends StatefulWidget {
  const AdminMemberPage({super.key, required this.client})
      : _section = _AdminPageSection.members;
  const AdminMemberPage.inquiries({super.key, required this.client})
      : _section = _AdminPageSection.inquiries;
  const AdminMemberPage.aiDiagnostics({super.key, required this.client})
      : _section = _AdminPageSection.aiDiagnostics;
  const AdminMemberPage.pointCosts({super.key, required this.client})
      : _section = _AdminPageSection.pointCosts;
  final SupabaseClient client;
  final _AdminPageSection _section;

  bool get showInquiries => _section == _AdminPageSection.inquiries;

  @override
  State<AdminMemberPage> createState() => _AdminMemberPageState();
}

class _AdminMemberPageState extends State<AdminMemberPage> {
  late final _repository = AdminMemberRepository(widget.client);
  late final String? _adminId;
  StreamSubscription<AuthState>? _authChanges;
  Timer? _searchDelay;
  Future<bool>? _authentication;
  bool _mfaPromptOpened = false;
  String _searchTerm = '';
  _InquiryFilter _inquiryFilter = _InquiryFilter.all;
  int _inboxVersion = 0;
  int _diagnosticsVersion = 0;

  @override
  void initState() {
    super.initState();
    _adminId = widget.client.auth.currentUser?.id;
    if (_requiresActiveMfa) {
      _authChanges = widget.client.auth.onAuthStateChange.listen((_) {
        if (mounted) setState(() {});
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _authenticate();
    });
  }

  @override
  void dispose() {
    unawaited(_authChanges?.cancel());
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
    if (!await _repository.isAdmin() || !_isCurrentAdmin) return false;
    final mfa = widget.client.auth.mfa;
    if (_hasMfa) {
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
    setState(() => _mfaPromptOpened = true);
    final code = await _requestText(
      context,
      title: l10n.admin_mfa,
      label: l10n.admin_mfa_code,
      instructions: enrollment == null ? null : l10n.admin_mfa_setup,
      setupKey: enrollment?.totp?.secret,
      setupQr: enrollment?.totp?.qrCode,
      verifyCode: (code) async {
        if (!_isCurrentAdmin) return false;
        await mfa.challengeAndVerify(factorId: factorId, code: code);
        return _isCurrentAdmin && _hasMfa;
      },
    );
    if (code == null) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
      if (enrollment != null &&
          widget.client.auth.currentUser?.id == _adminId) {
        await mfa.unenroll(factorId);
      }
      return false;
    }
    return _isCurrentAdmin && _hasMfa;
  }

  bool get _isCurrentAdmin =>
      mounted &&
      _adminId != null &&
      widget.client.auth.currentUser?.id == _adminId;

  Future<void> _openMember(
    BuildContext source, {
    required String memberId,
    required String displayName,
    String? inquiryPurpose,
  }) async {
    final l10n = source.l10n;
    final sourceRoute = ModalRoute.of(source);
    final purpose = inquiryPurpose ??
        await _requestText(source,
            title: l10n.admin_read_purpose, label: l10n.admin_read_purpose);
    if (!mounted || !source.mounted || purpose == null || !_isCurrentAdmin) {
      return;
    }
    final navigator = Navigator.of(source);
    final member = _MemberView(
      id: memberId,
      displayName: displayName,
      title: l10n.admin_member_viewing(displayName),
      purpose: purpose,
      close: () {
        if (!navigator.mounted || sourceRoute?.isActive != true) return;
        navigator.popUntil((route) => route == sourceRoute);
        if (inquiryPurpose == null) navigator.maybePop();
      },
    );

    await navigator.push(MaterialPageRoute<void>(
      builder: (context) => CommonScaffold(
        backgroundColor: Palette.gray10,
        appBar: _memberAppBar(context, member),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          _MemberStatusCard(
            repository: _repository,
            member: member,
            canUpdate: member.id != _adminId,
            isCurrentAdmin: () => _isCurrentAdmin,
          ),
          _AdminListCard(
            icon: Icons.toll_outlined,
            title: l10n.admin_points_grant,
            onTap: () => _openPointGrant(context, member),
          ),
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
            _AdminListCard(
              icon: icon,
              title: label,
              onTap: () => section == 'notifications'
                  ? _showEntry(context, member, section)
                  : _showEntries(context, member, section),
            ),
        ]),
      ),
    ));
  }

  Future<void> _openPointGrant(BuildContext context, _MemberView member) async {
    if (!_isCurrentAdmin) return;
    final balance = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (context) => _AdminPointGrantDialogue(
        repository: _repository,
        member: member,
        isCurrentAdmin: () => _isCurrentAdmin,
      ),
    );
    if (balance == null || !context.mounted || !_isCurrentAdmin) return;
    final l10n = context.l10n;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(l10n.admin_points_granted(
        NumberFormat.decimalPattern(l10n.localeName).format(balance),
      )),
    ));
  }

  DefaultCommonAppbar _memberAppBar(BuildContext context, _MemberView member) {
    return DefaultCommonAppbar(
      title: member.title,
      actions: [
        Tooltip(
          message: MaterialLocalizations.of(context).closeButtonTooltip,
          child: CommonIconButton(
            size: 44,
            primary: Colors.white,
            icon: const Icon(Icons.close, size: 24),
            onPressed: member.close,
          ),
        ),
      ],
    );
  }

  void _showEntries(
    BuildContext context,
    _MemberView member,
    String section, {
    String? folder,
  }) {
    if (!_isCurrentAdmin) return;
    var version = 0;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => CommonScaffold(
          backgroundColor: Palette.gray10,
          appBar: _memberAppBar(context, member),
          body: Column(children: [
            if (section == 'folders')
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: _AdminListCard(
                  icon: Icons.folder_off_outlined,
                  title: context.l10n.admin_unfiled,
                  onTap: () => _showEntries(context, member, 'study_items'),
                ),
              ),
            Expanded(
              child: _PagedEntries(
                key: ValueKey(version),
                load: (offset) => _repository.entries(
                    member.id, section, member.purpose, offset, folder),
                tile: (context, row) {
                  final label = row['label'] as String?;
                  final date = _dateLabel(context, row['recorded_at']);
                  return _AdminListCard(
                    icon: section == 'folders'
                        ? Icons.folder_outlined
                        : Icons.article_outlined,
                    title: section == 'inquiries'
                        ? _statusLabel(context, label)
                        : label ?? date ?? context.l10n.admin_unknown,
                    subtitle: [
                      if (label != null && date != null) date,
                      if (row['status'] != null)
                        _statusLabel(context, row['status']),
                    ].join(' · '),
                    onTap: () {
                      final id = row['id'] as String;
                      if (section == 'folders') {
                        _showEntries(context, member, 'study_items',
                            folder: id);
                      } else if (section == 'inquiries') {
                        _openInquiryDetail(
                          context,
                          inquiryId: id,
                          memberId: member.id,
                          memberName: member.displayName,
                          purpose: member.purpose,
                          onReplyChanged: () {
                            if (context.mounted) refresh(() => version++);
                          },
                        );
                      } else {
                        _showEntry(context, member, section, item: id);
                      }
                    },
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    ));
  }

  void _showEntry(
    BuildContext context,
    _MemberView member,
    String section, {
    String? item,
  }) {
    if (!_isCurrentAdmin) return;
    final detail = _repository.detail(member.id, section, member.purpose, item);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => CommonScaffold(
        backgroundColor: Palette.gray10,
        appBar: _memberAppBar(context, member),
        body: FutureBuilder(
          future: detail,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return EmptyStateWidget(
                text: context.l10n.error_generic,
                icon: Icons.error_outline,
              );
            }
            if (!snapshot.hasData) {
              return const Center(child: DefaultCircularProgressIndicator());
            }
            final row = snapshot.data!;
            final l10n = context.l10n;
            final fields = switch (section) {
              'diaries' => [
                  (l10n.admin_original, row['content']),
                  (l10n.admin_corrected, row['corrected_content']),
                  (l10n.feedback, _feedbackText(row['feedback'])),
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
                  _AdminDetailCard(label: label, value: value),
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
    return CommonScaffold(
      backgroundColor: Palette.gray10,
      resizeToAvoidBottomInset: true,
      appBar: DefaultCommonAppbar(
        title: switch (widget._section) {
          _AdminPageSection.inquiries => l10n.admin_inquiry_check,
          _AdminPageSection.aiDiagnostics => l10n.admin_ai_diagnostics,
          _AdminPageSection.pointCosts => l10n.admin_point_costs,
          _AdminPageSection.members => l10n.admin_member_select,
        },
        actions: [
          if (widget._section == _AdminPageSection.aiDiagnostics)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: l10n.admin_ai_diagnostics_refresh,
              onPressed: () => setState(() => _diagnosticsVersion++),
            ),
        ],
      ),
      floatingActionButton: widget._section != _AdminPageSection.members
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
            if (_mfaPromptOpened) return const SizedBox.shrink();
            return const Center(child: DefaultCircularProgressIndicator());
          }
          if (snapshot.data != true ||
              !_isCurrentAdmin ||
              (_requiresActiveMfa && !_hasMfa)) {
            return EmptyStateWidget(
              text: l10n.admin_list_auth_failed,
              icon: Icons.lock_outline,
            );
          }
          if (widget.showInquiries) {
            return _buildInquiryInbox(context);
          }
          if (widget._section == _AdminPageSection.pointCosts) {
            return _AdminPointCostsEditor(
              repository: _repository,
              canEdit: () => _isCurrentAdmin && _hasMfa,
            );
          }
          if (widget._section == _AdminPageSection.aiDiagnostics) {
            return _PagedEntries(
              key: ValueKey(_diagnosticsVersion),
              load: (cursor) => _repository.aiDiagnostics(
                beforeId: cursor == 0 ? null : cursor,
              ),
              pageSize: AdminMemberRepository.aiDiagnosticsPageSize,
              nextPageKey: (lastRow) => lastRow['id'] as int,
              tile: (context, row) => _AdminAiDiagnosticCard(
                row: row,
                onTap: () => _openAiDiagnostic(context, row),
              ),
            );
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
                tile: (context, row) => _AdminListCard(
                  icon: Icons.person_outline,
                  title: _memberName(context, row),
                  subtitle: (row['email'] ?? row['id']).toString(),
                  onTap: () => _openMember(
                    context,
                    memberId: row['id'] as String,
                    displayName: _memberName(context, row),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }

  bool get _requiresActiveMfa =>
      widget._section == _AdminPageSection.aiDiagnostics ||
      widget._section == _AdminPageSection.pointCosts;

  bool get _hasMfa =>
      widget.client.auth.mfa.getAuthenticatorAssuranceLevel().currentLevel ==
      AuthenticatorAssuranceLevels.aal2;

  void _openAiDiagnostic(BuildContext context, Map<String, dynamic> row) {
    bool canView() => _isCurrentAdmin && _hasMfa;
    if (!canView()) return;
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => _AdminAiDiagnosticDetailPage(
        row: row,
        repository: _repository,
        authChanges: widget.client.auth.onAuthStateChange,
        canView: canView,
      ),
    ));
  }

  Widget _buildInquiryInbox(BuildContext context) {
    final l10n = context.l10n;
    final filter = _inquiryFilter;
    final labels = [
      l10n.admin_inquiry_all,
      l10n.admin_inquiry_unanswered,
      l10n.inquiry_status_answered,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: CommonSlidingSegmented(
            initalValue: filter.index,
            onChanged: (index) {
              setState(() => _inquiryFilter = _InquiryFilter.values[index]);
            },
            children: [
              for (final (index, label) in labels.indexed)
                Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  child: Text(
                    label,
                    style: context.h7_600Style.copyWith(
                      color: index == filter.index
                          ? context.palette.onPrimary
                          : context.palette.onSurface,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: _PagedEntries(
            key: ValueKey((filter, _inboxVersion)),
            load: (offset) =>
                _repository.inquiries(offset, filter: filter.name),
            tile: _inquiryTile,
          ),
        ),
      ],
    );
  }

  Widget _inquiryTile(BuildContext context, Map<String, dynamic> row) {
    final l10n = context.l10n;
    final memberName = _memberName(context, row);
    return _AdminListCard(
      icon: Icons.chat_bubble_outline,
      title: '$memberName · ${_statusLabel(context, row['category'])}',
      subtitle: [
        row['has_reply'] == true
            ? l10n.inquiry_status_answered
            : l10n.admin_inquiry_unanswered,
        _dateLabel(context, row['recorded_at']),
      ].whereType<String>().join(' · '),
      onTap: () async {
        final purpose = await _requestText(context,
            title: l10n.admin_read_purpose, label: l10n.admin_read_purpose);
        if (!context.mounted || purpose == null || !_isCurrentAdmin) {
          return;
        }
        final memberId = row['member_id'] as String;
        await _openInquiryDetail(
          context,
          inquiryId: row['id'] as String,
          memberId: memberId,
          memberName: memberName,
          purpose: purpose,
          onViewMember: (source) => _openMember(
            source,
            memberId: memberId,
            displayName: memberName,
            inquiryPurpose: purpose,
          ),
        );
      },
    );
  }

  Future<void> _openInquiryDetail(
    BuildContext context, {
    required String inquiryId,
    required String memberId,
    required String memberName,
    required String purpose,
    Future<void> Function(BuildContext)? onViewMember,
    VoidCallback? onReplyChanged,
  }) async {
    if (!_isCurrentAdmin) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _AdminInquiryDetailPage(
        repository: _repository,
        inquiryId: inquiryId,
        memberId: memberId,
        memberName: memberName,
        purpose: purpose,
        isCurrentAdmin: () => _isCurrentAdmin,
        onViewMember: onViewMember,
        onReplyChanged: () {
          if (!_isCurrentAdmin) return;
          setState(() => _inboxVersion++);
          onReplyChanged?.call();
        },
      ),
    ));
  }
}

enum _AdminPageSection { members, inquiries, aiDiagnostics, pointCosts }

enum _InquiryFilter { all, unanswered, answered }

class _MemberView {
  const _MemberView({
    required this.id,
    required this.displayName,
    required this.title,
    required this.purpose,
    required this.close,
  });

  final String id;
  final String displayName;
  final String title;
  final String purpose;
  final VoidCallback close;
}

class _AdminListCard extends StatelessWidget {
  const _AdminListCard({
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _AdminCard(
        child: CommonListItem(
          title: title,
          subtitle: subtitle?.isNotEmpty == true ? subtitle : null,
          icon: icon,
          trailing: const Icon(Icons.chevron_right),
          showDivider: false,
          onTap: onTap,
        ),
      );
}

class _AdminDetailCard extends StatelessWidget {
  const _AdminDetailCard({required this.label, required this.value});

  final String label;
  final Object? value;

  @override
  Widget build(BuildContext context) => _AdminCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.h6_700Style),
              const SizedBox(height: 8),
              SelectableText(
                value == null || value == ''
                    ? context.l10n.admin_unknown
                    : value.toString(),
                style: context.h7_400Style,
              ),
            ],
          ),
        ),
      );
}

class _AdminCard extends StatelessWidget {
  const _AdminCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        elevation: 0,
        color: context.palette.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: context.palette.outlineVariant),
        ),
        child: SizedBox(width: double.infinity, child: child),
      );
}

class _PagedEntries extends StatefulWidget {
  const _PagedEntries({
    super.key,
    required this.load,
    required this.tile,
    this.pageSize = 30,
    this.nextPageKey,
  });
  final Future<List<Map<String, dynamic>>> Function(int) load;
  final Widget Function(BuildContext, Map<String, dynamic>) tile;
  final int pageSize;
  final int Function(Map<String, dynamic>)? nextPageKey;

  @override
  State<_PagedEntries> createState() => _PagedEntriesState();
}

class _PagedEntriesState extends State<_PagedEntries> {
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
      if (rows.length < widget.pageSize) {
        _paging.appendLastPage(rows);
      } else {
        final nextKey =
            widget.nextPageKey?.call(rows.last) ?? offset + widget.pageSize;
        _paging.appendPage(rows, nextKey);
      }
    } catch (error) {
      if (mounted) _paging.error = error;
    }
  }

  @override
  Widget build(BuildContext context) {
    return PagedListView<int, Map<String, dynamic>>(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 80),
      pagingController: _paging,
      builderDelegate: PagedChildBuilderDelegate(
        itemBuilder: (context, row, index) => widget.tile(context, row),
        noItemsFoundIndicatorBuilder: (context) => EmptyStateWidget(
          text: context.l10n.admin_empty,
          icon: Icons.inbox_outlined,
          shrinkWrap: true,
          topPadding: 64,
        ),
        firstPageProgressIndicatorBuilder: (_) =>
            const Center(child: DefaultCircularProgressIndicator()),
        newPageProgressIndicatorBuilder: (_) =>
            const Center(child: DefaultCircularProgressIndicator()),
        firstPageErrorIndicatorBuilder: _retry,
        newPageErrorIndicatorBuilder: _retry,
      ),
    );
  }

  Widget _retry(BuildContext context) {
    return _AdminRetry(
      message: _adminErrorMessage(
        context,
        _paging.error,
        context.l10n.admin_list_load_failed,
      ),
      onRetry: _paging.retryLastFailedRequest,
    );
  }
}

class _AdminRetry extends StatelessWidget {
  const _AdminRetry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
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
              label: context.l10n.action_retry,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

String _adminErrorMessage(
    BuildContext context, Object? error, String fallback) {
  final l10n = context.l10n;
  final code = error is PostgrestException ? error.code : null;
  return switch (code) {
    'PGRST202' || '42883' => l10n.admin_list_api_unavailable,
    '42501' || 'PGRST301' || 'PGRST303' => l10n.admin_list_auth_failed,
    _ => fallback,
  };
}

Future<String?> _requestText(
  BuildContext context, {
  required String title,
  required String label,
  String? instructions,
  String? setupKey,
  String? setupQr,
  Future<bool> Function(String)? verifyCode,
}) {
  final isMfa = verifyCode != null;
  var input = '';
  var submitting = false;
  var verificationFailed = false;
  return showDialog<String>(
    context: context,
    barrierDismissible: !isMfa,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) {
        Future<void> submit() async {
          if (submitting) return;
          final value = input;
          if (!isMfa) {
            Navigator.pop(context, value);
            return;
          }

          refresh(() {
            submitting = true;
            verificationFailed = false;
          });
          var verified = false;
          try {
            verified = await verifyCode(value);
          } catch (_) {
            // Keep the form open so the administrator can try another code.
          }
          if (!context.mounted) return;
          if (verified && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(context, value);
            return;
          }
          refresh(() {
            submitting = false;
            verificationFailed = true;
          });
        }

        final hasInput = isMfa ? input.length == 6 : input.isNotEmpty;
        final dialog = CommonFormDialogue(
          title: title,
          submitLabel: context.l10n.action_confirm,
          onSubmit: hasInput && !submitting ? submit : null,
          onCancel: isMfa ? null : () => Navigator.maybePop(context),
          isSubmitting: submitting,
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
              enabled: !submitting,
              autocorrect: !isMfa,
              enableSuggestions: !isMfa,
              keyboardType: isMfa ? TextInputType.number : TextInputType.text,
              inputFormatters:
                  isMfa ? [FilteringTextInputFormatter.digitsOnly] : null,
              maxLength: isMfa ? 6 : 300,
              errorText:
                  verificationFailed ? context.l10n.admin_mfa_retry : null,
              onChanged: (value) => refresh(() {
                input = value.trim();
                verificationFailed = false;
              }),
            ),
          ]),
        );
        return isMfa
            ? PopScope(canPop: false, child: dialog)
            : UnsavedChangesScope(
                hasUnsavedChanges: hasInput,
                child: dialog,
              );
      },
    ),
  );
}

String? _dateLabel(BuildContext context, Object? value) {
  final time = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
  if (time == null) return null;
  final material = MaterialLocalizations.of(context);
  return '${material.formatMediumDate(time)} ${material.formatTimeOfDay(TimeOfDay.fromDateTime(time))}';
}

String _memberName(BuildContext context, Map<String, dynamic> row) {
  for (final field in ['nickname', 'email']) {
    final value = (row[field] as String?)?.trim();
    if (value != null && value.isNotEmpty) return value;
  }
  return context.l10n.custom_default_nickname;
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
      'points' => context.l10n.inquiry_category_points,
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
