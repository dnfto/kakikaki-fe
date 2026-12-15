import 'dart:async';

import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/utils/log_utils.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 일기 조회·삭제·수정 관련 원격 데이터 소스 (Supabase)
@lazySingleton
class DiaryRemoteDataSource {
  static const _diaryColumns =
      'id, content, corrected_content, correction_notes, content_furigana, '
      'corrected_content_furigana, created_at, feedback_status, feedback_source, is_shared';

  SupabaseClient get _client =>
      SupabaseUtils.getClientOrNull() ??
      (throw StateError('Supabase is unavailable'));

  String? get currentUserId =>
      SupabaseUtils.getClientOrNull()?.auth.currentUser?.id;

  /// 사용자가 작성한 일기의 날짜 목록 조회
  Future<Set<DateTime>> getWrittenDates({required String userId}) async {
    final client = _client;

    final response = await client
        .from('diaries')
        .select('created_at')
        .eq('user_id', userId)
        .order('created_at', ascending: false);

    final writtenDates = <DateTime>{};
    for (final item in response as List) {
      try {
        final createdAtStr = item['created_at']?.toString();
        if (createdAtStr != null) {
          final createdAtUtc = DateTime.parse(createdAtStr);
          final createdAtLocal = createdAtUtc.toLocal();
          final dateOnly = DateTime(
            createdAtLocal.year,
            createdAtLocal.month,
            createdAtLocal.day,
          );
          writtenDates.add(dateOnly);
        }
      } catch (_) {
        continue;
      }
    }
    return writtenDates;
  }

  /// 특정 날짜의 일기 조회
  Future<DiaryListItem?> getDiaryByDate({
    required String userId,
    required DateTime date,
  }) async {
    final client = _client;

    final dateOnly = DateTime(date.year, date.month, date.day);
    final localStartOfDay = dateOnly;
    final localEndOfDay = DateTime(date.year, date.month, date.day + 1);
    final utcStartOfDay = localStartOfDay.toUtc();
    final utcEndOfDay = localEndOfDay.toUtc();

    final response = await client
        .from('diaries')
        .select(_diaryColumns)
        .eq('user_id', userId)
        .gte('created_at', utcStartOfDay.toIso8601String())
        .lt('created_at', utcEndOfDay.toIso8601String())
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();

    // Supabase의 Map 응답을 DiaryListItem 객체로 변환해 리턴
    if (response != null) {
      return DiaryListItem.fromJson(response);
    }
    return null;
  }

  /// 일기 삭제
  Future<void> deleteDiary({
    required String diaryId,
    required String userId,
  }) async {
    final client = _client;

    try {
      final deleted = await client
          .from('diaries')
          .delete()
          .eq('id', diaryId)
          .eq('user_id', userId)
          .select('id')
          .maybeSingle();
      if (deleted == null) return;

      final stats = await client
          .from('user_stats')
          .select('total_diaries_count')
          .eq('user_id', userId)
          .limit(1)
          .maybeSingle();

      if (stats != null) {
        final currentCount = stats['total_diaries_count'] as int? ?? 0;
        if (currentCount > 0) {
          await client.from('user_stats').update({
            'total_diaries_count': currentCount - 1,
          }).eq('user_id', userId);
        }
      }
    } catch (e, stackTrace) {
      Log.e(
        '일기 삭제 실패',
        name: 'DiaryRemoteDataSource',
        errorObject: e,
        stackTrace: stackTrace,
      );
      throw Exception('일기를 삭제하지 못했습니다.');
    }
  }

  Future<List<DiaryListItem>> getDiaries({required String userId}) async {
    final rows = await _client
        .from('diaries')
        .select(_diaryColumns)
        .eq('user_id', userId)
        .order('created_at', ascending: false);
    return rows.map(DiaryListItem.fromJson).toList();
  }

  Future<Set<String>> getProcessingDiaryIds({required String userId}) async {
    final rows = await _client
        .from('diaries')
        .select('id')
        .eq('user_id', userId)
        .inFilter('feedback_status', ['pending', 'processing']).timeout(
            const Duration(seconds: 8));
    return rows.map((row) => row['id']).whereType<String>().toSet();
  }

  Future<DiaryListItem> getDiary(String diaryId) async {
    final row = await _client
        .from('diaries')
        .select(_diaryColumns)
        .eq('id', diaryId)
        .eq('user_id', currentUserId ?? (throw StateError('Sign-in required')))
        .single();
    return DiaryListItem.fromJson(row);
  }

  Future<bool> getDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
  }) async {
    final row = await _client
        .from('diaries')
        .select('is_shared, share_feedback, feedback_status')
        .eq('id', diaryId)
        .eq('user_id', userId)
        .or('feedback_status.eq.completed,feedback_status.is.null')
        .single()
        .timeout(const Duration(seconds: 12));
    return row['feedback_status'] == 'completed' &&
        row['is_shared'] == true &&
        row['share_feedback'] == true;
  }

  Future<bool> setDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
    required bool shared,
  }) =>
      _client.rpc<bool>('set_my_diary_feedback_shared', params: {
        'p_diary_id': diaryId,
        'p_expected_user_id': userId,
        'p_shared': shared,
      }).timeout(const Duration(seconds: 12));

  Future<DiaryListItem?> getLatestDiary({required String userId}) async {
    final row = await _client
        .from('diaries')
        .select(_diaryColumns)
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .order('id', ascending: false)
        .limit(1)
        .maybeSingle();
    return row == null ? null : DiaryListItem.fromJson(row);
  }

  Future<List<SharedDiary>> getSharedDiaries(
      {SharedDiary? before, int? limit}) async {
    final page = _client
        .rpc<List<dynamic>>('list_shared_diaries', params: {
          if (before != null) ...{
            'p_before_date': before.date.toUtc().toIso8601String(),
            'p_before_id': before.id,
          },
        })
        .order('created_at', ascending: false)
        .order('id', ascending: false);
    final rows = await (limit == null ? page : page.limit(limit))
        .timeout(const Duration(seconds: 15));
    return rows.cast<Map<String, dynamic>>().map(SharedDiary.fromJson).toList();
  }

  Future<String> saveWithoutFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  }) async {
    final userId = currentUserId ?? (throw StateError('Sign-in required'));
    final date = payload.date;
    return _client.rpc<String>('save_diary_without_feedback', params: {
      'p_request_id': requestId,
      'p_expected_user_id': userId,
      'p_diary_id': payload.diaryId,
      'p_created_at':
          DateTime(date.year, date.month, date.day).toUtc().toIso8601String(),
      'p_content': payload.content,
      'p_language_code': languageCode,
      'p_is_shared': payload.isShared,
    }).timeout(const Duration(seconds: 20));
  }

  Future<String> submitForFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  }) async {
    final client = _client;
    final userId = currentUserId ?? (throw StateError('Sign-in required'));
    final date = payload.date;
    final cost = payload.expectedOnlineFeedbackCost;
    try {
      return await client.rpc<String>(
        cost == null
            ? 'submit_online_diary_feedback'
            : 'submit_online_diary_feedback_at_cost',
        params: {
          'p_request_id': requestId,
          'p_expected_user_id': userId,
          'p_diary_id': payload.diaryId,
          'p_created_at': DateTime(date.year, date.month, date.day)
              .toUtc()
              .toIso8601String(),
          'p_content': payload.content,
          'p_language_code': languageCode,
          'p_is_shared': payload.isShared,
          if (cost != null) 'p_expected_cost': cost,
        },
      ).timeout(const Duration(seconds: 20));
    } on PostgrestException catch (error) {
      if (error.message == 'insufficient_diary_points') {
        throw const InsufficientDiaryPoints();
      }
      if (error.message == 'diary_feedback_cost_changed') {
        throw const DiaryFeedbackCostChanged();
      }
      rethrow;
    }
  }

  Future<String> saveLocalFeedback(
    DiaryWritePayload payload,
    LocalDiaryFeedback feedback, {
    required String languageCode,
    required String requestId,
  }) async {
    final client = _client;
    final userId = currentUserId ?? (throw StateError('Sign-in required'));
    final date = payload.date;
    final params = <String, dynamic>{
      'p_request_id': requestId,
      'p_expected_user_id': userId,
      'p_diary_id': payload.diaryId,
      'p_created_at':
          DateTime(date.year, date.month, date.day).toUtc().toIso8601String(),
      'p_content': payload.content,
      'p_corrected': feedback.corrected,
      'p_reason': feedback.reason,
      'p_language_code': languageCode,
      'p_is_shared': payload.isShared,
      'p_share_feedback': payload.isShared,
      'p_terms': feedback.terms,
      if (feedback.originalFurigana case final furigana?)
        'p_original_furigana': furigana,
      if (feedback.correctedFurigana case final furigana?)
        'p_corrected_furigana': furigana,
    };
    final details = <String, dynamic>{
      if (feedback.spellingFeedback.isNotEmpty ||
          feedback.corrected == payload.content)
        'p_spelling_feedback': feedback.spellingFeedback
            .map((item) => item.toJson())
            .toList(growable: false),
      if (feedback.recommendations.isNotEmpty)
        'p_recommendations': [
          for (final item in feedback.recommendations)
            {
              'type': item.type,
              'word': item.word,
              'reading': item.reading,
              'pos': item.pos,
            },
        ],
    };
    try {
      return await client.rpc<String>(
        'save_local_diary_feedback',
        params: {...params, ...details},
      ).timeout(const Duration(seconds: 12));
    } on PostgrestException catch (error) {
      if (details.isEmpty || error.code != 'PGRST202') rethrow;
      // An older project only accepts the original correction fields.
      return client
          .rpc<String>('save_local_diary_feedback', params: params)
          .timeout(const Duration(seconds: 12));
    }
  }

  Future<DiaryFeedbackResult?> getSharedDiaryFeedback(String diaryId) async {
    final data = await _client.rpc<Map<String, dynamic>?>(
      'get_shared_diary_feedback',
      params: {'p_diary_id': diaryId},
    ).timeout(const Duration(seconds: 15));
    return data == null ? null : DiaryFeedbackResult.fromJson(data);
  }

  Stream<DiaryListItem?> watchUpdates({String? diaryId}) {
    final userId = currentUserId;
    if (userId == null) return const Stream.empty();

    final client = _client;
    late final StreamController<DiaryListItem?> controller;
    RealtimeChannel? channel;
    controller = StreamController<DiaryListItem?>(
      onListen: () {
        channel = client
            .channel('diaries:${diaryId ?? userId}:${_nextChannelId++}')
            .onPostgresChanges(
              // A local correction inserts a processing row and completes it
              // in one transaction. Keep both events in the same stream.
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'diaries',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: diaryId == null ? 'user_id' : 'id',
                value: diaryId ?? userId,
              ),
              callback: (payload) {
                if (controller.hasListener &&
                    payload.newRecord['user_id'] == userId) {
                  controller.add(DiaryListItem.fromJson(payload.newRecord));
                }
              },
            )
            .subscribe((status, _) {
          if (controller.hasListener &&
              status == RealtimeSubscribeStatus.subscribed) {
            controller.add(null);
          }
        });
      },
      onCancel: () async {
        if (channel != null) await client.removeChannel(channel!);
      },
    );
    return controller.stream;
  }

  static int _nextChannelId = 0;
}
