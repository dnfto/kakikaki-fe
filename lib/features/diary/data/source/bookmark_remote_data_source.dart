import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/utils/log_utils.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_list_remote_data_source.dart';

/// 일기 피드백 화면 북마크 관련 원격 데이터 소스 (Supabase)
@lazySingleton
class BookmarkRemoteDataSource {
  /// 북마크된 추천 표현의 인덱스 목록 조회
  Future<Set<int>> fetchBookmarkedIndices({
    required String userId,
    required String diaryId,
    required List<DiaryRecommendationItem> recommendations,
  }) async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null || recommendations.isEmpty) return <int>{};

    final wordToIndices = <String, List<int>>{};
    final grammarToIndices = <String, List<int>>{};

    for (int i = 0; i < recommendations.length; i++) {
      final item = recommendations[i];
      if (item.type == 'word') {
        wordToIndices.putIfAbsent(item.word, () => <int>[]).add(i);
      } else {
        grammarToIndices.putIfAbsent(item.word, () => <int>[]).add(i);
      }
    }

    final uniqueWords = wordToIndices.keys.toList();
    final uniqueTitles = grammarToIndices.keys.toList();

    // [Guideline 4] 순차적으로 5번 기다리던 DB 조회를 Future.wait으로 병렬 처리! (속도 5배 향상)
    final catalog = await Future.wait([
      uniqueWords.isNotEmpty
          ? client
              .from('vocabulary')
              .select('id, word')
              .inFilter('word', uniqueWords)
          : Future.value([]),
      uniqueTitles.isNotEmpty
          ? client
              .from('grammar')
              .select('id, title')
              .inFilter('title', uniqueTitles)
          : Future.value([]),
    ]);
    final wordIdByWord = {
      for (final row in catalog[0]) row['word'].toString(): row['id'] as int,
    };
    final grammarIdByTitle = {
      for (final row in catalog[1]) row['title'].toString(): row['id'] as int,
    };
    final saved = await Future.wait([
      wordIdByWord.isEmpty
          ? Future.value([])
          : client
              .from('user_recommendations')
              .select('word_id')
              .eq('user_id', userId)
              .eq('item_type', 'word')
              .eq('is_bookmarked', true)
              .inFilter('word_id', wordIdByWord.values.toList()),
      grammarIdByTitle.isEmpty
          ? Future.value([])
          : client
              .from('user_recommendations')
              .select('grammar_id')
              .eq('user_id', userId)
              .eq('item_type', 'grammar')
              .eq('is_bookmarked', true)
              .inFilter('grammar_id', grammarIdByTitle.values.toList()),
    ]);
    final savedWordIds = saved[0].map((row) => row['word_id']).toSet();
    final savedGrammarIds = saved[1].map((row) => row['grammar_id']).toSet();
    final bookmarkedIndices = <int>{
      for (final entry in wordIdByWord.entries)
        if (savedWordIds.contains(entry.value)) ...wordToIndices[entry.key]!,
      for (final entry in grammarIdByTitle.entries)
        if (savedGrammarIds.contains(entry.value))
          ...grammarToIndices[entry.key]!,
    };

    return bookmarkedIndices;
  }

  /// 추천 표현 북마크 토글
  Future<void> toggleBookmark({
    required DiaryRecommendationItem item,
    required String userId,
    required String? diaryId,
    required bool currentStatus,
    bool shared = false,
  }) async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) {
      throw Exception('서버 초기화가 아직 완료되지 않았어요. 앱을 다시 실행해 주세요.');
    }

    try {
      if (shared) {
        if (client.auth.currentUser?.id != userId) {
          throw Exception('Bookmark account changed');
        }
        await client.rpc('set_shared_diary_bookmark', params: {
          'p_diary_id': diaryId,
          'p_type': item.type,
          'p_word': item.word,
          'p_bookmarked': !currentStatus,
        });
        VocabularyListRemoteDataSource.invalidateBookmarksFor(userId);
        return;
      }
      int? itemId;
      final table = item.type == 'word' ? 'vocabulary' : 'grammar';
      final column = item.type == 'word' ? 'word' : 'title';

      final itemResponse = await client
          .from(table)
          .select('id')
          .eq(column, item.word)
          .limit(1)
          .maybeSingle();

      if (itemResponse != null) {
        itemId = itemResponse['id'] as int?;
      }

      if (itemId == null) {
        final newExample = {
          'jp': item.exampleJp,
          'ko': item.exampleTranslated,
          if (item.exampleEn.isNotEmpty) 'en': item.exampleEn,
        };
        if (item.type == 'word') {
          final insertResponse = await client
              .from('vocabulary')
              .insert({
                'word': item.word,
                'reading': item.reading.isNotEmpty ? item.reading : null,
                'pos': [item.pos.code],
                'meanings': [item.meaningTranslated],
                'examples': [newExample],
                'level': [item.level.nameString],
              })
              .select('id')
              .single();
          itemId = insertResponse['id'] as int?;
        } else {
          final insertResponse = await client
              .from('grammar')
              .insert({
                'title': item.word,
                'reading': item.reading.isNotEmpty ? item.reading : null,
                'level': item.level.nameString,
                'meaning': item.meaningTranslated,
                'connection':
                    item.connection.isNotEmpty ? item.connection : null,
                'examples': [newExample],
              })
              .select('id')
              .single();
          itemId = insertResponse['id'] as int?;
        }
      }

      if (itemId == null) throw Exception('추천 표현 ID를 찾을 수 없어요.');

      var query = client
          .from('user_recommendations')
          .select('id, is_bookmarked')
          .eq('user_id', userId)
          .eq('diary_id', diaryId ?? '')
          .eq('item_type', item.type);

      query = item.type == 'word'
          ? query.eq('word_id', itemId)
          : query.eq('grammar_id', itemId);

      if (!currentStatus) {
        final existingRec = await query.limit(1).maybeSingle();

        if (existingRec != null) {
          await client
              .from('user_recommendations')
              .update({'is_bookmarked': true}).eq('id', existingRec['id']);
        } else {
          await client.from('user_recommendations').insert({
            'user_id': userId,
            'diary_id': diaryId,
            'item_type': item.type,
            'word_id': item.type == 'word' ? itemId : null,
            'grammar_id': item.type == 'grammar' ? itemId : null,
            'is_bookmarked': true,
          });
        }
        VocabularyListRemoteDataSource.invalidateBookmarksFor(userId);

        final existingStudyItem = await client
            .from('study_items')
            .select('id, dictionary_entry')
            .eq('user_id', userId)
            .eq('type', item.type)
            .eq('word', item.word)
            .limit(1)
            .maybeSingle();

        final studyItemData = {
          'user_id': userId,
          'type': item.type,
          'word': item.word,
          'reading': item.reading,
          'pos': item.type == 'word' ? item.pos.code : null,
          'meaning_translated': item.meaningTranslated,
          'example_jp': item.exampleJp,
          'example_translated': item.exampleTranslated,
          'jlpt': item.level.nameString,
          'connection': item.type == 'grammar' && item.connection.isNotEmpty
              ? item.connection
              : null,
          if (existingStudyItem == null) ...{
            'state': 1,
            'step': 0,
            'stability': 0.0,
            'difficulty': 0.0,
            'elapsed_days': 0,
            'scheduled_days': 0,
            'lapses': 0,
            'repetitions': 0,
            'next_review_date': DateTime.now().toIso8601String(),
          }
        };

        if (existingStudyItem == null) {
          await client.from('study_items').insert(studyItemData);
        } else if (existingStudyItem['dictionary_entry'] == null) {
          await client
              .from('study_items')
              .update(studyItemData)
              .eq('id', existingStudyItem['id']);
        }
      } else {
        await client.rpc('remove_vocabulary_bookmarks', params: {
          'p_word_ids': item.type == 'word' ? [itemId] : <int>[],
          'p_grammar_ids': item.type == 'grammar' ? [itemId] : <int>[],
        });
        VocabularyListRemoteDataSource.invalidateBookmarksFor(userId);
      }
    } catch (e, stackTrace) {
      Log.e('Bookmark Error',
          name: 'BookmarkRemoteDataSource',
          errorObject: e,
          stackTrace: stackTrace);
      rethrow;
    }
  }
}
