import 'package:injectable/injectable.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/domain/model/part_of_speech.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_detail_info.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/dictionary/data/word_examples.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 단어/문법 상세 Supabase 통신 DataSource
@lazySingleton
class VocabularyDetailRemoteDataSource {
  Future<VocabularyDetailInfo?> fetchDetailById(int id,
      {String? userId, VocabularyType type = VocabularyType.word}) async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) return null;

    if (type == VocabularyType.grammar) {
      return _fetchGrammarDetail(client, id, userId);
    }
    return _fetchVocabularyDetail(client, id, userId);
  }

  Future<VocabularyDetailInfo?> _fetchVocabularyDetail(
      SupabaseClient client, int id, String? userId) async {
    final json = await client
        .from('vocabulary')
        .select('id, word, reading, ruby, pos, meanings, examples, level')
        .eq('id', id)
        .limit(1)
        .maybeSingle();

    if (json == null) return null;

    final word = (json['word'] ?? '').toString();
    final studyItem = await _fetchStudyItem(client, userId, 'word', word);
    final dictionaryEntry = studyItem?['dictionary_entry'];
    final stored = VocabularyEntry.fromVocabJson({
      ...json,
      'study_item_id': studyItem?['id'],
      'folder_id': studyItem?['folder_id'],
    }, 'word');
    final item = dictionaryEntry is Map<String, dynamic>
        ? VocabularyEntry.fromDictionaryJson(
            dictionaryEntry,
            id: id,
            level: stored.level,
            studyItemId: stored.studyItemId,
            folderId: stored.folderId,
          )
        : stored;

    final snapshot =
        dictionaryEntry is Map<String, dynamic> ? dictionaryEntry : null;
    final examplesFuture = WordExamples.forBookmark(client, json, snapshot);
    final diaryId = snapshot == null
        ? await _fetchBookmarkedDiary(client, userId, 'word_id', id)
        : null;
    final examples = await examplesFuture;
    final first = examples.firstOrNull;

    return VocabularyDetailInfo(
      word: item.word,
      reading: item.reading,
      ruby: item.ruby,
      pos: item.pos,
      meaningTranslated: item.meaningTranslated,
      exampleJp: first?['jp'] ?? '',
      exampleTranslated: first?['ko'] ?? '',
      exampleEn: first?['en'] ?? '',
      examples: examples,
      level: item.level,
      diaryId: diaryId,
      type: item.type.name,
      studyItemId: item.studyItemId,
      folderId: item.folderId,
    );
  }

  Future<VocabularyDetailInfo?> _fetchGrammarDetail(
      SupabaseClient client, int id, String? userId) async {
    final json = await client
        .from('grammar')
        .select('id, title, reading, ruby, level, meaning, examples')
        .eq('id', id)
        .limit(1)
        .maybeSingle();

    if (json == null) return null;

    final title = (json['title'] ?? '').toString();
    final studyItem = await _fetchStudyItem(client, userId, 'grammar', title);
    final diaryId =
        await _fetchBookmarkedDiary(client, userId, 'grammar_id', id);

    final examples = (json['examples'] as List?) ?? [];
    Map<String, dynamic> firstExample = {};
    if (examples.isNotEmpty && examples.first is Map<String, dynamic>) {
      firstExample = examples.first as Map<String, dynamic>;
    }
    final level = (json['level'] ?? 'ETC').toString();

    return VocabularyDetailInfo(
      word: title,
      reading: (json['reading'] ?? '').toString(),
      ruby: (json['ruby'] as String?)?.isNotEmpty == true
          ? json['ruby'] as String?
          : null,
      pos: PartOfSpeech.etc,
      meaningTranslated: _extractLocalizedMeaning(json['meaning']),
      exampleJp: (firstExample['jp'] ?? '').toString(),
      exampleTranslated: (firstExample['ko'] ?? '').toString(),
      exampleEn: (firstExample['en'] ?? '').toString(),
      examples: examples.whereType<Map<String, dynamic>>().toList(),
      level: JLPTLevel.fromString(level),
      diaryId: diaryId,
      type: 'grammar',
      studyItemId: studyItem?['id']?.toString(),
      folderId: studyItem?['folder_id']?.toString(),
    );
  }

  Future<Map<String, dynamic>?> _fetchStudyItem(
      SupabaseClient client, String? userId, String type, String word) async {
    if (userId == null) return null;
    return client
        .from('study_items')
        .select(type == 'word'
            ? 'id, folder_id, dictionary_entry'
            : 'id, folder_id')
        .eq('user_id', userId)
        .eq('type', type)
        .eq('word', word)
        .limit(1)
        .maybeSingle();
  }

  Future<String?> _fetchBookmarkedDiary(SupabaseClient client, String? userId,
      String referenceColumn, int id) async {
    if (userId == null) return null;
    final recommendation = await client
        .from('user_recommendations')
        .select('diary_id')
        .eq('user_id', userId)
        .eq(referenceColumn, id)
        .eq('is_bookmarked', true)
        .not('diary_id', 'is', null)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return recommendation?['diary_id']?.toString();
  }
}

String _extractLocalizedMeaning(dynamic raw) {
  if (raw == null) return '';

  if (raw is Map) {
    final locale = getIt<GlobalBloc>().state.locale;
    final code = locale.languageCode;
    final map = raw.cast<String, dynamic>();

    return [map[code], map['ko'], map['en'], map['ja']]
        .whereType<String>()
        .firstWhere((s) => s.trim().isNotEmpty, orElse: () => '');
  }

  if (raw is List) {
    return raw.isNotEmpty ? raw.first.toString() : '';
  }

  return raw.toString();
}
