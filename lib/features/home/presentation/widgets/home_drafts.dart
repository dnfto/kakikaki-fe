import 'dart:async';

import 'package:flutter/material.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/router/router.dart';
import 'package:kakikaki/app/widget/card/diary_card.dart';
import 'package:kakikaki/app/widget/dialogue/common_dialogue.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/domain/model/diary_draft.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';

class HomeDrafts extends StatefulWidget {
  const HomeDrafts({
    super.key,
    required this.userId,
    required this.onDiarySaved,
    this.processing,
  });

  final String userId;
  final VoidCallback onDiarySaved;
  final DiaryWritePayload? processing;

  @override
  State<HomeDrafts> createState() => _HomeDraftsState();
}

class _HomeDraftsState extends State<HomeDrafts> {
  final _store = DiaryDraftStore.instance;
  late Future<List<DiaryDraft>> _drafts;
  late final StreamSubscription<String> _changes;

  @override
  void initState() {
    super.initState();
    _drafts = _store.load(widget.userId);
    _changes = _store.changes.listen((accountId) {
      if (mounted && accountId == widget.userId) _reload();
    });
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  void _reload() {
    final drafts = _store.load(widget.userId);
    setState(() {
      _drafts = drafts;
    });
  }

  bool get _isCurrentAccount {
    final session = getIt<GlobalBloc>().state;
    return session.isLoggedIn && session.user?.id == widget.userId;
  }

  Future<void> _open(DiaryDraft draft) async {
    if (!_isCurrentAccount) return;
    final saved = await DiaryWriteRoute(
      dateMillis: draft.date.millisecondsSinceEpoch,
      diaryId: draft.diaryId,
      draftId: draft.id,
    ).push<bool>(context);
    if (saved == true && mounted && _isCurrentAccount) {
      widget.onDiarySaved();
    }
  }

  Future<void> _delete(DiaryDraft draft) async {
    if (!_isCurrentAccount) return;
    final l10n = context.l10n;
    final confirmed = await CommonDialogue.showTwoChoiceConfirmDialogue(
      context: context,
      title: l10n.home_delete_draft,
      content: l10n.home_delete_draft_confirm,
      elevatedButtonText: l10n.action_delete,
    );
    if (confirmed != true || !mounted || !_isCurrentAccount) return;
    try {
      await _store.delete(widget.userId, draft.id);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.error_generic)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<DiaryDraft>>(
      future: _drafts,
      builder: (context, snapshot) {
        final processing = widget.processing;
        final entries = snapshot.data?.where((draft) =>
            processing == null ||
            draft.id !=
                DiaryDraftStore.idFor(processing.date, processing.diaryId) ||
            draft.content.trim() != processing.content.trim());
        if (!snapshot.hasError && (entries == null || entries.isEmpty)) {
          return const SizedBox.shrink();
        }
        final l10n = context.l10n;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l10n.home_drafts, style: context.h5_700Style),
              const SizedBox(height: 12),
              if (snapshot.hasError)
                Row(
                  children: [
                    Expanded(child: Text(l10n.error_generic)),
                    TextButton(
                        onPressed: _reload, child: Text(l10n.action_retry)),
                  ],
                )
              else
                for (final draft in entries!)
                  Padding(
                    key: ValueKey(draft.id),
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildCard(context, draft),
                  ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCard(BuildContext context, DiaryDraft draft) {
    final l10n = context.l10n;
    final date = draft.date.toLocal();
    return DiaryCard(
      diary: DiaryListItem(
        id: draft.id,
        content: draft.content,
        createdAt: date,
      ),
      date: l10n.diary_list_date_format(date.year, date.month, date.day),
      onTap: () => _open(draft),
      action: IconButton(
        icon: const Icon(Icons.edit_outlined, size: 20),
        tooltip: l10n.home_resume_draft,
        onPressed: () => _open(draft),
      ),
      trailingAction: IconButton(
        icon: const Icon(Icons.delete_outline, size: 20),
        tooltip: l10n.home_delete_draft,
        onPressed: () => _delete(draft),
      ),
    );
  }
}
