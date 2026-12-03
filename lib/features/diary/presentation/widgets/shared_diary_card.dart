import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/card/diary_card.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/presentation/page/shared_diary_feedback_page.dart';

class SharedDiaryCard extends StatelessWidget {
  const SharedDiaryCard({
    super.key,
    required this.entry,
    this.maxContentLines,
  });

  final SharedDiary entry;
  final int? maxContentLines;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final date = entry.date.toLocal();
    return DiaryCard(
      diary: DiaryListItem(
        id: entry.id,
        content: entry.content,
        createdAt: entry.date,
      ),
      author: entry.nickname ?? l10n.custom_default_nickname,
      date: l10n.diary_list_date_format(date.year, date.month, date.day),
      maxContentLines: maxContentLines,
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => SharedDiaryFeedbackPage(diaryId: entry.id),
        ),
      ),
    );
  }
}
