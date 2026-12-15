import 'package:flutter/services.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';

/// Insert one finalized speech result at the current selection, respecting the
/// same Unicode character limit as manual input. Never overwrite composing text.
TextEditingValue insertDictation(
    TextEditingValue value, String recognized, int maxLength) {
  if (!value.composing.isCollapsed || recognized.trim().isEmpty) return value;
  final text = value.text;
  final selection = value.selection;
  final valid = selection.isValid && selection.end <= text.length;
  final start = valid ? selection.start : text.length;
  final end = valid ? selection.end : text.length;
  final remaining =
      maxLength - DiaryLengthLimit.count(text.replaceRange(start, end, ''));
  if (remaining <= 0) return value;
  final insertion =
      String.fromCharCodes(recognized.trim().runes.take(remaining));
  return TextEditingValue(
    text: text.replaceRange(start, end, insertion),
    selection: TextSelection.collapsed(offset: start + insertion.length),
  );
}
