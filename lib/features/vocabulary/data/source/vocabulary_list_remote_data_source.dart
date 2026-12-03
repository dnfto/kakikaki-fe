import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class VocabularyListRemoteDataSource {
  const VocabularyListRemoteDataSource();

  Future<List<VocabularyEntry>> fetchBookmarks(
    SupabaseClient client,
    String userId, {
    bool wordsOnly = false,
  }) async {
    var bookmarkQuery = client
        .from('user_recommendations')
        .select('word_id, grammar_id, created_at')
        .eq('user_id', userId)
        .eq('is_bookmarked', true);
    if (wordsOnly) bookmarkQuery = bookmarkQuery.eq('item_type', 'word');
    final userRecResponse = await bookmarkQuery
        .order('created_at', ascending: false)
        .order('id', ascending: false);

    final wordIds = <int>{};
    final grammarIds = <int>[];

    for (final rec in userRecResponse) {
      final w = rec['word_id'];
      final g = rec['grammar_id'];

      if (w != null) wordIds.add(w as int);
      if (g != null) grammarIds.add(g as int);
    }

    final futures = await Future.wait([
      wordIds.isNotEmpty
          ? client
              .from('vocabulary')
              .select('id, word, reading, ruby, pos, meanings, examples, level')
              .inFilter('id', wordIds.toList())
          : Future.value([]),
      grammarIds.isNotEmpty
          ? client
              .from('grammar')
              .select('id, title, reading, ruby, level, meaning, examples')
              .inFilter('id', grammarIds)
          : Future.value([]),
    ]);

    final vocabItems = futures[0];
    final grammarItems = futures[1];

    final vocabWords =
        vocabItems.map((item) => item['word'] as String).toList();

    final grammarTitles =
        grammarItems.map((item) => item['title'] as String).toList();

    final studyFutures = await Future.wait([
      vocabWords.isNotEmpty
          ? client
              .from('study_items')
              .select('id, folder_id, word, dictionary_entry')
              .eq('user_id', userId)
              .eq('type', 'word')
              .inFilter('word', vocabWords)
          : Future.value([]),
      grammarTitles.isNotEmpty
          ? client
              .from('study_items')
              .select('id, folder_id, word')
              .eq('user_id', userId)
              .eq('type', 'grammar')
              .inFilter('word', grammarTitles)
          : Future.value([]),
    ]);

    final vocabStudyItems = studyFutures[0];
    final grammarStudyItems = studyFutures[1];

    final vocabStudyMap = {
      for (final item in vocabStudyItems)
        item['word']: {
          'id': item['id']?.toString(),
          'folder_id': item['folder_id']?.toString(),
          'dictionary_entry': item['dictionary_entry'],
        }
    };

    final grammarStudyMap = {
      for (final item in grammarStudyItems)
        item['word']: {
          'id': item['id']?.toString(),
          'folder_id': item['folder_id']?.toString(),
        }
    };

    final vocabList = vocabItems.map<VocabularyEntry>((item) {
      final word = item['word'] as String?;
      final studyItem = word != null ? vocabStudyMap[word] : null;

      final vocabulary = VocabularyEntry.fromVocabJson({
        ...item,
        'study_item_id': studyItem?['id'],
        'folder_id': studyItem?['folder_id']
      }, 'word');
      final dictionaryEntry = studyItem?['dictionary_entry'];
      if (dictionaryEntry is Map<String, dynamic>) {
        return VocabularyEntry.fromDictionaryJson(
          dictionaryEntry,
          id: vocabulary.id,
          level: vocabulary.level,
          studyItemId: vocabulary.studyItemId,
          folderId: vocabulary.folderId,
        );
      }
      return vocabulary;
    }).toList();

    final grammarList = grammarItems.map<VocabularyEntry>((item) {
      final title = item['title'] as String?;
      final studyItem = title != null ? grammarStudyMap[title] : null;

      return VocabularyEntry.fromGrammarJson({
        ...item,
        'study_item_id': studyItem?['id'],
        'folder_id': studyItem?['folder_id']
      }, 'grammar');
    }).toList();

    if (wordsOnly) {
      final byId = {for (final word in vocabList) word.id: word};
      return [
        for (final id in wordIds)
          if (byId[id] case final word?) word,
      ];
    }
    return [...vocabList, ...grammarList];
  }
}
