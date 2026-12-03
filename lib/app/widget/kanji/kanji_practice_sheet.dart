import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/bottom_sheet/common_bottom_sheet.dart';
import 'package:kakikaki/app/widget/kanji/kanji_practice_widget.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/extension.dart';
import 'package:kakikaki/core/utils/kanji_db_helper.dart';
import 'package:kakikaki/features/dictionary/data/kanji_related_vocabulary.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';

class KanjiPracticeSheet extends StatefulWidget {
  const KanjiPracticeSheet._({required this.kanji});

  static Future<void> show({
    required BuildContext context,
    required String kanji,
  }) {
    final character =
        KanjiDbHelper.ideographPattern.firstMatch(kanji)?.group(0);
    if (character == null) return Future.value();

    return context.showModalCommonBottomSheet<void>(
      CommonBottomSheet(
        heightFactor: 0.72,
        isDragHandle: true,
        child: KanjiPracticeSheet._(kanji: character),
      ),
    );
  }

  final String kanji;

  @override
  State<KanjiPracticeSheet> createState() => _KanjiPracticeSheetState();
}

class _KanjiPracticeSheetState extends State<KanjiPracticeSheet> {
  late final _relatedWords = KanjiRelatedVocabulary().find(widget.kanji);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ColoredBox(
      color: context.palette.surfaceContainer,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KanjiPracticeWidget(kanji: widget.kanji),
                  const SizedBox(height: 16),
                  Text(
                    l10n.kanji_practice_related_words(widget.kanji),
                    style: context.h5_700Style,
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: FutureBuilder<List<KanjiRelatedWord>>(
              future: _relatedWords,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const SliverToBoxAdapter(
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final words = snapshot.data ?? const [];
                if (words.isEmpty) {
                  return SliverToBoxAdapter(
                    child: Text(
                      snapshot.hasError
                          ? l10n.kanji_practice_related_failed
                          : l10n.kanji_practice_related_empty,
                      style: context.h7_400Style,
                    ),
                  );
                }
                return SliverList.builder(
                  itemCount: words.length,
                  itemBuilder: (context, index) {
                    final word = words[index];
                    return VocabularyListItemCard(
                      item: word.item,
                      isSelected: false,
                      isSelectionMode: false,
                      isBookmarked: word.isBookmarked,
                      showLevel: word.item.level != JLPTLevel.etc,
                      isReadOnly: true,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
