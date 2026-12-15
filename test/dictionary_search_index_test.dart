import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_search_index.dart';

String entry(String word, String reading, String gloss,
        {String? level, int? id, String? pos}) =>
    jsonEncode({
      'jmdict': {'word': word, 'reading': reading, 'id': id, 'pos': pos},
      'wiktionary': {'gloss': gloss},
      if (level != null) 'jlpt': level,
    });

Iterable<String> words(List<Map<String, dynamic>> matches) =>
    matches.map((match) => match['jmdict']['word'] as String);

void main() {
  test('finds public Korean equivalents and English terms without a wiki gloss',
      () {
    final index = DictionarySearchIndex([
      jsonEncode({
        'jmdict': {'word': '経営者', 'reading': 'けいえいしゃ', 'pos': 'noun'},
        'krdict': [
          {'ko': '경영자', 'definition': '기업을 경영하는 사람'}
        ],
        'english': ['manager']
      })
    ]);
    for (final query in ['경영자', 'manager', 'ケイエイシャ', '기업을 경영하는']) {
      expect(words(index.search(query, offset: 0, limit: 1)), ['経営者']);
    }
  });
  final index = DictionarySearchIndex([
    entry('子猫', 'こねこ', '아기 고양이'),
    entry('猫', 'ねこ', '고양이.', level: 'N5'),
    entry('猫舌', 'ねこじた', '고양이처럼 뜨거운 음식을 잘 못 먹는 체질'),
    entry('韓国語', 'かんこくご', '한국의 말, 언어. 한국어.'),
  ]);

  test('matches an existing spelling through either kana reading', () {
    for (final query in ['猫', 'ねこ', 'ネコ']) {
      expect(words(index.search(query, offset: 0, limit: 1)), ['猫']);
      expect(
        words(index.search(query, offset: 1, limit: 2)),
        ['猫舌', '子猫'],
      );
    }
  });

  test('searches Korean meanings and returns the original data', () {
    final matches = index.search(' 고양이 ', offset: 0, limit: 3);
    expect(words(matches), ['猫', '猫舌', '子猫']);
    expect(matches.first['wiktionary']['gloss'], '고양이.');
    expect(words(index.search('한국어', offset: 0, limit: 1)), ['韓国語']);
    expect(index.search('없는 항목', offset: 0, limit: 1), isEmpty);
  });

  test('filters by level before paging and keeps unclassified words', () {
    expect(words(index.search('', level: JLPTLevel.n5, offset: 0, limit: 40)),
        ['猫']);
    expect(
        index.search('', level: JLPTLevel.n5, offset: 1, limit: 40), isEmpty);
    expect(
        words(index.search('고양이', level: JLPTLevel.etc, offset: 0, limit: 40)),
        ['猫舌', '子猫']);
  });

  test('applies legacy levels to the exact installed entry', () {
    final legacyIndex = DictionarySearchIndex(
      [
        entry('上手', 'じょうず', '잘함', id: 42, pos: 'noun'),
        entry('上手', 'じょうず', '능숙한', id: 42, pos: 'na-adj'),
        entry('上手', 'うわて', '우위', id: 42, pos: 'noun'),
      ],
      legacyLevels: {'42\t上手\tじょうず\tnoun': 'N5'},
    );
    final tagged =
        legacyIndex.search('', level: JLPTLevel.n5, offset: 0, limit: 40);
    expect(tagged.single['jlpt'], 'N5');
    expect(tagged.single['jmdict']['pos'], 'noun');
    expect(legacyIndex.search('', level: JLPTLevel.etc, offset: 0, limit: 40),
        hasLength(2));
  });
}
