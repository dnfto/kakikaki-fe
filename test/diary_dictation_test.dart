import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/diary/presentation/widgets/diary_dictation.dart';

void main() {
  test('inserts Japanese at selection and respects Unicode length', () {
    const value = TextEditingValue(
        text: '今日は。', selection: TextSelection.collapsed(offset: 3));
    final next = insertDictation(value, '晴れです', 7);
    expect(next.text, '今日は晴れで。');
    expect(next.selection.baseOffset, 6);
  });
  test('preserves existing composing text, replaces selected text', () {
    const composing =
        TextEditingValue(text: '今日', composing: TextRange(start: 0, end: 2));
    expect(insertDictation(composing, '雨', 100), composing);
    const value = TextEditingValue(
        text: '今日は雨', selection: TextSelection(baseOffset: 3, extentOffset: 4));
    expect(insertDictation(value, '𠮷', 4).text, '今日は𠮷');
  });
}
