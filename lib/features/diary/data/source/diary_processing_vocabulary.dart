import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_lookup.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_list_remote_data_source.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';

typedef DiaryProcessingVocabulary = ({
  List<VocabularyEntry> words,
  bool bookmarked,
});

Future<DiaryProcessingVocabulary> loadDiaryProcessingVocabulary() async {
  final client = SupabaseUtils.getClientOrNull();
  final member = client?.auth.currentUser?.id;
  if (client != null && member != null) {
    final bookmarks = await const VocabularyListRemoteDataSource()
        .fetchBookmarks(client, member, wordsOnly: true)
        .timeout(const Duration(seconds: 4), onTimeout: () => const [])
        .onError<Exception>((_, __) => const []);
    if (member == client.auth.currentUser?.id && bookmarks.isNotEmpty) {
      return (words: bookmarks, bookmarked: true);
    }
  }

  return loadRandomDiaryProcessingVocabulary();
}

Future<DiaryProcessingVocabulary> loadRandomDiaryProcessingVocabulary() async {
  final entries = await DictionaryLookup().randomEntries();
  return (
    words: entries.map(VocabularyEntry.fromDictionaryJson).toList(),
    bookmarked: false,
  );
}
