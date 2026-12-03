import 'package:flutter/material.dart';
import 'package:kakikaki/core/utils/kanji_db_helper.dart';

class KanjiTapText extends StatelessWidget {
  const KanjiTapText({
    super.key,
    required this.text,
    required this.style,
    required this.onKanjiTap,
  });

  final String text;
  final TextStyle style;
  final ValueChanged<String>? onKanjiTap;

  @override
  Widget build(BuildContext context) {
    Text label(String value) =>
        Text(value, style: style, textScaler: TextScaler.noScaling);

    final onTap = onKanjiTap;
    if (onTap == null) return label(text);
    final matches = KanjiDbHelper.ideographPattern.allMatches(text);
    if (matches.isEmpty) return label(text);

    final pieces = <Widget>[];
    var cursor = 0;
    for (final match in matches) {
      if (cursor < match.start) {
        pieces.add(label(text.substring(cursor, match.start)));
      }
      final kanji = match.group(0)!;
      pieces
          .add(GestureDetector(onTap: () => onTap(kanji), child: label(kanji)));
      cursor = match.end;
    }
    if (cursor < text.length) pieces.add(label(text.substring(cursor)));
    return Row(mainAxisSize: MainAxisSize.min, children: pieces);
  }
}
