import 'package:flutter/material.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';

class DiaryCard extends StatelessWidget {
  const DiaryCard({
    super.key,
    required this.diary,
    this.onTap,
    this.isProcessing = false,
    this.isFailed = false,
    this.date,
    this.author,
    this.maxContentLines,
    this.action,
    this.trailingAction,
  });

  final DiaryListItem diary;
  final VoidCallback? onTap;
  final bool isProcessing;
  final bool isFailed;
  final String? date;
  final String? author;
  final int? maxContentLines;
  final Widget? action;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final contentLines = maxContentLines ?? (onTap != null ? 3 : null);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Palette.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Palette.gray20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.book,
                  size: 20,
                  color: context.palette.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    author ?? date ?? context.l10n.diary_card_default_title,
                    style: context.h6_700Style,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                // UI 분기
                if (isProcessing) ...[
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: context.palette.primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    context.l10n.diary_card_status_analyzing,
                    style: context.h8_400Style.copyWith(
                      color: Palette.gray50,
                    ),
                  ),
                ] else if (isFailed) ...[
                  Icon(
                    Icons.error_outline,
                    size: 16,
                    color: context.palette.error,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    context.l10n.diary_card_status_failed,
                    style: context.h8_400Style.copyWith(
                      color: context.palette.error,
                    ),
                  ),
                ] else if (action != null)
                  action!
                else if (onTap != null) ...[
                  Text(
                    context.l10n.diary_card_view_feedback,
                    style: context.h8_600Style.copyWith(
                      color: context.palette.primary,
                    ),
                  ),
                ],
                if (onTap != null && action == null) ...[
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_ios,
                      size: 16, color: Palette.gray40),
                ],
                if (trailingAction != null) trailingAction!,
              ],
            ),
            if (author != null && date != null) ...[
              const SizedBox(height: 4),
              Text(date!, style: context.h8_400Style),
            ],
            const SizedBox(height: 12),
            Text(
              onTap == null
                  ? diary.content
                  : diary.content.characters.take(100).toString(),
              style: context.h7_400Style.copyWith(
                color: Palette.gray70,
              ),
              maxLines: contentLines,
              overflow: contentLines == null ? null : TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
