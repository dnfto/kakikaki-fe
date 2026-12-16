import 'package:flutter/material.dart';
import 'package:kakikaki/core/extension/context_extension.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_content.dart';
import 'package:kakikaki/features/dictionary/data/word_examples.dart';

/// Compact diary picker. Never make network requests for each list row.
class DictionaryExamples extends StatelessWidget {
  const DictionaryExamples({super.key, required this.entry});

  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ExampleRow>>(
      key: ObjectKey(entry),
      future: WordExamples.reviewed(entry),
      initialData: dictionaryExampleRows(entry),
      builder: (context, snapshot) {
        final examples = (snapshot.data ?? const <ExampleRow>[])
            .where((row) => row['ko'] != '' || row['en'] != '')
            .toList();
        if (examples.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.study_label_example),
              _pair(examples.first),
              if (examples.length > 1)
                Material(
                  color: Colors.transparent,
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                        '${context.l10n.study_card_other_examples_title} (${examples.length - 1})'),
                    children: examples.skip(1).map(_pair).toList(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _pair(ExampleRow row) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final key in ['jp', 'ko', 'en'])
            if (row[key] != '') Text(row[key] as String),
        ],
      );
}
