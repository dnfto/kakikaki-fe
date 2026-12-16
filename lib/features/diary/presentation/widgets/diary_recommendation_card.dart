import 'package:flutter/material.dart';
import 'package:kakikaki/app/constants/constants.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/app/widget/view/common_chip.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_language.dart';

class DiaryRecommendationCard extends StatelessWidget {
  const DiaryRecommendationCard({
    super.key,
    required this.item,
    required this.isBookmarked,
    required this.examplesExpanded,
    required this.onBookmark,
    required this.onToggleExamples,
  });

  final DiaryRecommendationItem item;
  final bool isBookmarked;
  final bool examplesExpanded;
  final VoidCallback onBookmark;
  final VoidCallback onToggleExamples;

  @override
  Widget build(BuildContext context) {
    final languageCode = Localizations.localeOf(context).languageCode;
    final examples = diaryExamples(item.examples, languageCode);
    final first = examples.firstOrNull;
    final exampleJp =
        first == null ? item.exampleJp : (first['jp'] ?? '').toString();
    final translated = first == null
        ? diaryTranslation(
            {'ko': item.exampleTranslated, 'en': item.exampleEn}, languageCode)
        : diaryTranslation(first, languageCode);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: Palette.white, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CommonChip(
                  label: item.type == 'grammar'
                      ? context.l10n.diary_feedback_chip_grammar
                      : context.l10n.diary_feedback_chip_vocabulary,
                  labelColor: context.palette.onPrimary,
                  backgroundColor: context.palette.primary),
              const SizedBox(width: 6),
              CommonChip(label: item.level.nameString),
              const Spacer(),
              IconButton(
                icon: Icon(
                    isBookmarked ? Icons.bookmark : Icons.bookmark_border,
                    color: isBookmarked
                        ? context.palette.primary
                        : Palette.gray50),
                onPressed: onBookmark,
              ),
            ],
          ),
          const SizedBox(height: 8),
          RubyText(
              text: (item.ruby != null && item.ruby!.isNotEmpty)
                  ? item.ruby!
                  : item.word,
              baseStyle: context.h4_700Style.copyWith(height: 1.2)),
          if (item.meaningTranslated.isNotEmpty) ...[
            const SizedBox(height: 2),
            RubyText(
                text: item.meaningTranslated, baseStyle: context.h6_600Style),
          ],
          const SizedBox(height: 8),
          if (item.type == 'grammar' && item.connection.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                  color: Palette.gray10, borderRadius: Dimens.tagRadius),
              child: Text(
                  context.l10n
                      .diary_feedback_connection_format(item.connection),
                  style: context.h7_600Style),
            ),
            const SizedBox(height: 8),
          ],
          if (exampleJp.isNotEmpty || examples.length > 1)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: RubyText(
                      text: exampleJp,
                      baseStyle:
                          context.h6_400Style.copyWith(color: Palette.gray70))),
              if (examples.length > 1)
                IconButton(
                  tooltip: context.l10n.study_card_other_examples_title,
                  isSelected: examplesExpanded,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  selectedIcon: const Icon(Icons.keyboard_arrow_up_rounded),
                  color: context.palette.primary,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  onPressed: onToggleExamples,
                ),
            ]),
          if (languageCode != 'ja' && translated.isNotEmpty)
            Text(translated,
                style: context.h7_400Style.copyWith(color: Palette.gray60)),
          if (examplesExpanded) ...[
            for (final ex in examples.skip(1))
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RubyText(
                            text: (ex['jp'] ?? '').toString(),
                            baseStyle: context.h6_400Style),
                        if (languageCode != 'ja' &&
                            diaryTranslation(ex, languageCode).isNotEmpty)
                          Text(diaryTranslation(ex, languageCode))
                      ])),
          ],
        ],
      ),
    );
  }
}
