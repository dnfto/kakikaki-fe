import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:kakikaki/app/constants/palette.dart';
import 'package:kakikaki/app/widget/kanji/kanji_practice_sheet.dart';
import 'package:kakikaki/core/utils/kanji_db_helper.dart';

final _rubyPattern = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');

class RubyTextWithHighlights extends StatefulWidget {
  const RubyTextWithHighlights({
    super.key,
    required this.originalText,
    required this.text,
    required this.baseStyle,
    required this.highlightColor,
    this.isFuriganaVisible = true,
  });

  final String originalText;
  final String text;
  final TextStyle baseStyle;
  final Color highlightColor;
  final bool isFuriganaVisible;

  @override
  State<RubyTextWithHighlights> createState() => _RubyTextWithHighlightsState();
}

class _RubyTextWithHighlightsState extends State<RubyTextWithHighlights> {
  final _recognizers = <String, TapGestureRecognizer>{};
  late List<TextRange> _highlights;

  @override
  void initState() {
    super.initState();
    _updateHighlights();
  }

  @override
  void didUpdateWidget(covariant RubyTextWithHighlights oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.originalText != widget.originalText ||
        oldWidget.text != widget.text) {
      _updateHighlights();
    }
  }

  void _updateHighlights() {
    String base(String text) =>
        text.replaceAllMapped(_rubyPattern, (match) => match.group(1)!);
    _highlights = _changedRanges(base(widget.originalText), base(widget.text));
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers.values) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.text.isEmpty) return const SizedBox.shrink();

    final style = DefaultTextStyle.of(context).style.merge(widget.baseStyle);
    final fontSize = style.fontSize ?? 14.0;
    const lineHeight = 1.8;
    final bodyStyle = style.copyWith(fontSize: fontSize, height: lineHeight);
    final rubyBaseStyle = style.copyWith(fontSize: fontSize, height: 1.25);
    final rubyStyle = style.copyWith(
      fontSize: (fontSize * 0.6).clamp(10.0, fontSize - 2),
      color: widget.isFuriganaVisible ? Palette.gray40 : Colors.transparent,
      height: 1.0,
      fontWeight: FontWeight.normal,
    );

    final spans = <InlineSpan>[];
    var cursor = 0;
    var baseOffset = 0;
    for (final match in _rubyPattern.allMatches(widget.text)) {
      final before = widget.text.substring(cursor, match.start);
      _addSpans(spans, before, baseOffset, bodyStyle);
      baseOffset += before.length;

      final base = match.group(1)!;
      final baseSpans = <InlineSpan>[];
      _addSpans(baseSpans, base, baseOffset, rubyBaseStyle);
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.baseline,
        baseline: TextBaseline.alphabetic,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          verticalDirection: VerticalDirection.up,
          children: [
            RichText(
              text: TextSpan(children: baseSpans),
              textScaler: TextScaler.noScaling,
            ),
            Text(match.group(2)!,
                style: rubyStyle, textScaler: TextScaler.noScaling),
          ],
        ),
      ));
      baseOffset += base.length;
      cursor = match.end;
    }
    _addSpans(spans, widget.text.substring(cursor), baseOffset, bodyStyle);

    return RichText(
      text: TextSpan(children: spans),
      strutStyle: StrutStyle(
        fontSize: fontSize,
        height: lineHeight,
        forceStrutHeight: true,
      ),
      textScaler: TextScaler.noScaling,
    );
  }

  void _addSpans(
      List<InlineSpan> spans, String text, int offset, TextStyle normalStyle) {
    if (text.isEmpty) return;
    final highlightStyle = normalStyle.copyWith(
      color: widget.highlightColor,
      fontWeight: FontWeight.bold,
    );

    var cursor = 0;
    for (final match in KanjiDbHelper.ideographPattern.allMatches(text)) {
      _addPlainSpans(spans, text.substring(cursor, match.start),
          offset + cursor, normalStyle, highlightStyle);

      final kanji = match.group(0)!;
      final start = offset + match.start;
      final end = offset + match.end;
      final changed =
          _highlights.any((range) => range.start < end && range.end > start);
      spans.add(TextSpan(
        text: kanji,
        style: changed ? highlightStyle : normalStyle,
        recognizer: _recognizers.putIfAbsent(
          kanji,
          () => TapGestureRecognizer()
            ..onTap =
                () => KanjiPracticeSheet.show(context: context, kanji: kanji),
        ),
      ));
      cursor = match.end;
    }
    _addPlainSpans(spans, text.substring(cursor), offset + cursor, normalStyle,
        highlightStyle);
  }

  void _addPlainSpans(List<InlineSpan> spans, String text, int offset,
      TextStyle normalStyle, TextStyle highlightStyle) {
    if (text.isEmpty) return;
    var cursor = 0;
    for (final range in _highlights) {
      if (range.end <= offset) continue;
      if (range.start >= offset + text.length) break;

      final start = (range.start - offset).clamp(0, text.length);
      final end = (range.end - offset).clamp(0, text.length);
      if (cursor < start) {
        spans.add(
            TextSpan(text: text.substring(cursor, start), style: normalStyle));
      }
      spans.add(
          TextSpan(text: text.substring(start, end), style: highlightStyle));
      cursor = end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor), style: normalStyle));
    }
  }
}

// Keep the longest sequence of unchanged graphemes and convert the gaps in
// the corrected text to UTF-16 offsets for the text spans.
List<TextRange> _changedRanges(String original, String corrected) {
  if (original == corrected) return const [];
  final before = original.characters.toList();
  final after = corrected.characters.toList();
  var first = 0;
  var offset = 0;
  while (first < before.length &&
      first < after.length &&
      before[first] == after[first]) {
    offset += after[first].length;
    first++;
  }

  var beforeEnd = before.length;
  var afterEnd = after.length;
  var end = corrected.length;
  while (beforeEnd > first &&
      afterEnd > first &&
      before[beforeEnd - 1] == after[afterEnd - 1]) {
    end -= after[afterEnd - 1].length;
    beforeEnd--;
    afterEnd--;
  }

  final beforeLength = beforeEnd - first;
  final afterLength = afterEnd - first;
  if (afterLength == 0) return const [];
  if (beforeLength == 0) return [TextRange(start: offset, end: end)];
  // The original diary is capped at 1,000 characters. Bound the table for
  // unusually long historical server responses.
  if (beforeLength * afterLength > 8000000) return const [];
  final common =
      List.generate(beforeLength + 1, (_) => Uint16List(afterLength + 1));
  for (var i = beforeLength - 1; i >= 0; i--) {
    final row = common[i];
    final next = common[i + 1];
    for (var j = afterLength - 1; j >= 0; j--) {
      final skipOriginal = next[j];
      final skipCorrected = row[j + 1];
      row[j] = before[first + i] == after[first + j]
          ? 1 + next[j + 1]
          : (skipOriginal > skipCorrected ? skipOriginal : skipCorrected);
    }
  }

  final ranges = <TextRange>[];
  var i = 0;
  var j = 0;
  int? start;
  while (j < afterLength) {
    final grapheme = after[first + j];
    if (i < beforeLength && before[first + i] == grapheme) {
      if (start != null) ranges.add(TextRange(start: start, end: offset));
      start = null;
      i++;
    } else if (i < beforeLength && common[i + 1][j] >= common[i][j + 1]) {
      i++;
      continue;
    } else {
      start ??= offset;
    }
    offset += grapheme.length;
    j++;
  }
  if (start != null) ranges.add(TextRange(start: start, end: offset));
  return ranges;
}
