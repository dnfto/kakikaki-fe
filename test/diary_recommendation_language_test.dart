import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/diary/data/mapper/diary_recommendation_mapper.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_language.dart';

void main() {
  test('missing language never substitutes another translation', () {
    expect(diaryTranslation({'en': 'read', 'ja': '読む'}, 'ko'), '');
    expect(diaryTranslation({'ko': '읽다'}, 'en'), '');
    expect(diaryTranslation({'en': 'read'}, 'ja'), '');
    expect(diaryTranslation({'ko': ' 읽다 '}, 'ko'), '읽다');
    expect(diaryTranslation('read', 'ko'), '');
  });
  test('use a matching translation and keep each Japanese sentence paired', () {
    const examples = [
      {'jp': '一', 'en': 'one'},
      {'jp': '二', 'ko': '둘'},
      {'jp': '三', 'ko': '셋'}
    ];
    final ko = diaryExamples(examples, 'ko');
    expect(ko.map((e) => e['jp']), ['二', '一', '三']);
    expect(diaryTranslation(ko.first, 'ko'), '둘');
    expect(diaryTranslation(ko[1], 'ko'), '');
    expect(diaryExamples(examples, 'en'), examples);
    expect(diaryExamples(examples, 'ja'), examples);
  });
  test(
      'joined recommendations deduplicate within each type and ignore missing rows',
      () {
    final rows = mapDiaryRecommendations([
      {'word_id': 1, 'vocabulary': null},
      {
        'word_id': 1,
        'vocabulary': <String, dynamic>{'word': '機会'}
      },
      {
        'word_id': 1,
        'vocabulary': <String, dynamic>{'word': '機会'}
      },
      {
        'grammar_id': 1,
        'grammar': <String, dynamic>{'title': '〜ながら'}
      },
    ], languageCode: 'ko');
    expect(rows.map((item) => item.word), ['機会', '〜ながら']);
  });

  test('joined grammar uses selected meaning and example', () {
    const raw = {
      'grammar_id': 1,
      'grammar': {
        'title': '〜から',
        'meaning': {'ko': '부터', 'en': 'from'},
        'examples': [
          {'jp': '朝から', 'ko': '아침부터'},
          {'jp': '今日から', 'en': 'from today'}
        ]
      }
    };
    final item = mapDiaryRecommendations([raw], languageCode: 'en').single;
    expect(item.meaningTranslated, 'from');
    expect(item.exampleJp, '今日から');
    expect(item.exampleEn, 'from today');
    expect(
        mapDiaryRecommendations([raw], languageCode: 'ja')
            .single
            .meaningTranslated,
        '');
  });
}
