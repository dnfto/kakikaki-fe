import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/dictionary/data/offline_dictionary.dart';

class DictionaryLookup {
  final offline = OfflineDictionary();

  Future<List<Map<String, dynamic>>> search(String query,
      {required bool useOfflinePack, required int offset}) async {
    if (useOfflinePack) return offline.search(query, offset: offset);

    final client = SupabaseUtils.getClientOrNull() ??
        (throw StateError('Dictionary lookup is unavailable'));
    final rows = await client.rpc<List<dynamic>>('search_dictionary',
        params: {'p_query': query.trim(), 'p_offset': offset});
    return [for (final row in rows) row['entry'] as Map<String, dynamic>];
  }
}
