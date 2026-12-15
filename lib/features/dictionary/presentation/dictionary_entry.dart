import 'package:flutter/material.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_content.dart';

class DictionaryEntry extends StatelessWidget {
  const DictionaryEntry(
      {super.key, required this.entry, this.initiallyExpanded = false});
  final Map<String, dynamic> entry;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final jmdict = entry['jmdict'] as Map<String, dynamic>;
    final pair = entry['tatoeba'] as Map<String, dynamic>?;
    final sentences = [
      if (pair != null)
        for (final lang in ['ja', 'ko']) pair[lang] as Map<String, dynamic>
    ];
    return ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      title: Text(jmdict['word'] as String),
      subtitle: Text("${jmdict['reading']} · ${dictionaryMeaning(entry)}"),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final sentence in sentences) Text(sentence['text'] as String),
      ],
    );
  }
}
