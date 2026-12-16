import 'package:flutter/material.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/core/extension/context_extension.dart';

/// Both entry points use the same typography and left edge, including translations.
class WordDetailContent extends StatelessWidget {
  const WordDetailContent({
    super.key,
    required this.meaning,
    required this.examples,
    this.enableKanjiTap = true,
  });

  final String meaning;
  final List<Map<String, dynamic>> examples;
  final bool enableKanjiTap;

  @override
  Widget build(BuildContext context) {
    final heading = context.h5_600Style;
    final body = context.h6_400Style;
    Widget line(String text) => enableKanjiTap || text.contains('](')
        ? RubyText(text: text, baseStyle: body, usePopup: enableKanjiTap)
        : Text(text, style: body);
    final rows = [
      for (final example in examples)
        [
          for (final key in ['jp', 'ko', 'en'])
            if (example[key] is String &&
                (example[key] as String).trim().isNotEmpty)
              (example[key] as String).trim(),
        ],
    ]..removeWhere((row) => row.isEmpty);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (meaning.trim().isNotEmpty) ...[
          Text(context.l10n.study_label_meaning, style: heading),
          const SizedBox(height: 4),
          line(meaning),
        ],
        if (rows.isNotEmpty) ...[
          if (meaning.trim().isNotEmpty) const SizedBox(height: 8),
          Text(context.l10n.study_label_example, style: heading),
          const SizedBox(height: 4),
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) const SizedBox(height: 8),
            ...row.map(line),
          ],
        ],
      ],
    );
  }
}
