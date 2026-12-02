import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class DictionaryEntry extends StatelessWidget {
  const DictionaryEntry(
      {super.key, required this.entry, this.initiallyExpanded = false});
  final Map<String, dynamic> entry;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final jmdict = entry['jmdict'] as Map<String, dynamic>;
    final wiktionary = entry['wiktionary'] as Map<String, dynamic>;
    final pair = entry['tatoeba'] as Map<String, dynamic>?;
    final sentences = [
      if (pair != null)
        for (final lang in ['ja', 'ko']) pair[lang] as Map<String, dynamic>
    ];
    return ExpansionTile(
      initiallyExpanded: initiallyExpanded,
      title: Text(jmdict['word'] as String),
      subtitle: Text("${jmdict['reading']} · ${wiktionary['gloss']}"),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final sentence in sentences) Text(sentence['text'] as String),
        Wrap(
          children: [
            _sourceLink('JMdict · EDRDG · CC BY-SA 4.0',
                Uri.https('www.edrdg.org', '/edrdg/licence.html')),
            _sourceLink('한국어 위키낱말사전 · CC BY-SA 4.0',
                Uri.https('ko.wiktionary.org', "/wiki/${wiktionary['page']}")),
            for (final sentence in sentences)
              _sourceLink(
                  "Tatoeba · ${sentence['author']} · CC BY 2.0 FR",
                  Uri.https(
                      'tatoeba.org', "/en/sentences/show/${sentence['id']}")),
          ],
        ),
      ],
    );
  }

  Widget _sourceLink(String label, Uri uri) => TextButton(
        onPressed: () async {
          await launchUrl(uri, mode: LaunchMode.externalApplication);
        },
        child: Text(label),
      );
}
