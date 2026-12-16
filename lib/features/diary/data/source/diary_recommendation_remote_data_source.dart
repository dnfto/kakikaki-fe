import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 일기 추천 단어/문법 원격 데이터 소스 (Supabase)
@lazySingleton
class DiaryRecommendationRemoteDataSource {
  Future<bool> fillMissingOfflineRecommendations(String diaryId) async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) return false;
    try {
      return await client.rpc<bool>(
        'fill_my_missing_offline_diary_recommendations',
        params: {'p_diary_id': diaryId},
      );
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST202') return false;
      rethrow;
    }
  }

  /// 외래 키로 연결된 어휘와 문형을 추천 목록과 함께 한 번에 읽습니다.
  Future<List<Map<String, dynamic>>> fetchRecommendations(
      String diaryId) async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) {
      throw Exception('서버 초기화가 아직 완료되지 않았어요. 앱을 다시 실행해 주세요.');
    }

    return client
        .from('user_recommendations')
        .select('word_id,grammar_id,'
            'vocabulary(word,reading,ruby,pos,meanings,examples,level),'
            'grammar(title,reading,ruby,level,meaning,connection,examples)')
        .eq('diary_id', diaryId)
        .order('created_at', ascending: false)
        .order('id');
  }
}
