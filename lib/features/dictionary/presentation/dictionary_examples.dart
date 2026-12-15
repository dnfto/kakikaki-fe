import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kakikaki/core/extension/context_extension.dart';

/// Reads the bundled reviewed examples even with an older installed pack.
class DictionaryExamples extends StatelessWidget {
  const DictionaryExamples(
      {super.key, required this.entry, this.showAll = false});

  final Map<String, dynamic> entry;
  final bool showAll;
  static final Future<Map<String, dynamic>> _overlay = rootBundle
      .loadString('assets/data/dictionary_examples.json')
      .then((value) => jsonDecode(value) as Map<String, dynamic>);

  @override
  Widget build(BuildContext context) {
    final head = entry['jmdict'] as Map;
    final key = [head['word'], head['reading'], head['pos']].join('\t');
    return FutureBuilder<Map<String, dynamic>>(
      future: _overlay,
      builder: (context, snapshot) {
        final pairs = <Object?, Map>{};
        for (final pair in [
          entry['tatoeba'],
          ...?entry['tatoeba_examples'] as List?,
          ...?snapshot.data?[key] as List?,
        ]) {
          if (pair is Map &&
              pair['ja'] is Map &&
              (showAll || pair['ko'] is Map || pair['en'] is Map)) {
            final id = pair['ja']['id'];
            pairs[id] = {...?pairs[id], ...pair};
          }
        }
        if (pairs.isEmpty && entry['krdict'] is! List) {
          return const SizedBox.shrink();
        }
        final examples = pairs.values.toList();
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (entry['krdict'] is List)
                if (showAll)
                  ..._definitions()
                else
                  Material(
                    color: Colors.transparent,
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(context.l10n.study_label_meaning),
                      children: _definitions(),
                    ),
                  ),
              if (examples.isNotEmpty) ...[
                Text(context.l10n.study_label_example),
                if (showAll) ...examples.map(_pair) else _pair(examples.first),
              ],
              if (!showAll && examples.length > 1)
                Material(
                    color: Colors.transparent,
                    child: ExpansionTile(
                      key: ValueKey(key),
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                          '${context.l10n.study_card_other_examples_title} (${examples.length - 1})'),
                      children: examples.skip(1).map(_pair).toList(),
                    )),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _definitions() => [
        for (final sense in (entry['krdict'] as List).whereType<Map>())
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(sense['ko'].toString()),
            subtitle: Text(sense['definition'].toString()),
          ),
      ];

  Widget _pair(Map pair) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(pair['ja']['text'].toString()),
          if (pair['ko'] != null) Text(pair['ko']['text'].toString()),
          if (pair['en'] != null) Text(pair['en']['text'].toString()),
        ],
      );
}
