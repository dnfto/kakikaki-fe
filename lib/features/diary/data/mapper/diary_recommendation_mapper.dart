import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/domain/model/part_of_speech.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_language.dart';

/// Maps the two foreign-key joins to the same card. A missing join can
/// occur on older projects or when a catalog entry is no longer visible.
Iterable<DiaryRecommendationItem> mapDiaryRecommendations(
  Iterable<Map<String, dynamic>> rows, {
  required String languageCode,
}) sync* {
  final seen = <(String, int)>{};
  for (final row in rows) {
    final isWord = row['word_id'] != null;
    final type = isWord ? 'word' : 'grammar';
    final id = row[isWord ? 'word_id' : 'grammar_id'];
    final data = row[isWord ? 'vocabulary' : 'grammar'];
    if (id is! int || data is! Map<String, dynamic>) continue;

    final word = data[isWord ? 'word' : 'title'];
    if (word is! String || word.trim().isEmpty || !seen.add((type, id))) {
      continue;
    }

    // The catalog stores a primary grade followed by alternate labels.
    // The first element is authoritative even when it is ungraded.
    final levels = data['level'];
    final grade = levels is List ? levels.firstOrNull : levels;
    final pos = data['pos'];
    final ruby = data['ruby'];
    final examples = diaryExamples(data['examples'], languageCode);
    final first = examples.firstOrNull;
    yield DiaryRecommendationItem(
      type: type,
      word: word,
      reading: data['reading']?.toString() ?? '',
      ruby: ruby is String && ruby.isNotEmpty ? ruby : null,
      level: JLPTLevel.fromString(grade?.toString() ?? ''),
      pos: pos is List
          ? PartOfSpeech.fromString(pos.firstOrNull?.toString() ?? '')
          : PartOfSpeech.etc,
      meaningTranslated:
          diaryTranslation(data[isWord ? 'meanings' : 'meaning'], languageCode),
      connection: data['connection']?.toString() ?? '',
      exampleJp: first?['jp']?.toString() ?? '',
      exampleTranslated: first?['ko']?.toString() ?? '',
      exampleEn: first?['en']?.toString() ?? '',
      examples: examples,
    );
  }
}
