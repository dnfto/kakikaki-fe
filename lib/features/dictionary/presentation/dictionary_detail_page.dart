import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/text/kanji_annai.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/app/widget/view/common_appbar.dart';
import 'package:kakikaki/app/widget/view/common_chip.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/dictionary/presentation/dictionary_examples.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';

/// Uses the downloaded entry directly; no server vocabulary ID is required.
class DictionaryDetailPage extends StatelessWidget {
  const DictionaryDetailPage({super.key, required this.entry});

  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final item = VocabularyEntry.fromDictionaryJson(entry);
    final l10n = context.l10n;
    return Scaffold(
      appBar: DefaultCommonAppbar(
        title: l10n.vocabulary_detail_title,
        leading: BackButton(onPressed: () => Navigator.of(context).pop()),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(spacing: 6, runSpacing: 6, children: [
                CommonChip(label: l10n.vocabulary_detail_vocabulary_label),
                CommonChip(
                    label: item.pos.getLabel(
                        Localizations.localeOf(context).languageCode)),
                if (item.level != JLPTLevel.etc)
                  CommonChip(label: item.level.nameString),
              ]),
              const SizedBox(height: 16),
              Center(
                child: RubyText(
                  text: item.ruby ?? item.word,
                  baseStyle: context.h2_700Style,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: KanjiAnnai(),
              ),
              if (item.meaningTranslated.isNotEmpty) ...[
                Text(l10n.study_label_meaning, style: context.h5_600Style),
                const SizedBox(height: 4),
                Text(item.meaningTranslated, style: context.h6_400Style),
                const SizedBox(height: 20),
              ],
              DictionaryExamples(entry: entry, showAll: true),
            ],
          ),
        ),
      ),
    );
  }
}
