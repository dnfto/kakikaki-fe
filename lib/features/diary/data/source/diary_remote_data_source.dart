import 'dart:async';

import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/utils/log_utils.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/diary/domain/model/diary_length_limit.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 일기 조회·삭제·수정 관련 원격 데이터 소스 (Supabase)
@lazySingleton
class DiaryRemoteDataSource {
  static const _diaryColumns =
      'id, content, corrected_content, correction_notes, content_furigana, '
      'corrected_content_furigana, created_at, feedback_status';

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

  Future<DiaryListItem> getDiary(String diaryId) async {
    final row = await _client
        .from('diaries')
        .select(_diaryColumns)
        .eq('id', diaryId)
        .eq('user_id', currentUserId ?? (throw StateError('Sign-in required')))
        .single();
    return DiaryListItem.fromJson(row);
  }

  Future<String> submitForFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
  }) async {
    final client = _client;
    final userId = currentUserId ?? (throw StateError('Sign-in required'));
    final values = {
      'content': payload.content,
      'char_count': DiaryLengthLimit.count(payload.content),
      'feedback_status': 'pending',
      'language_code': languageCode,
    };

    final diaryId = payload.diaryId;
    if (diaryId != null) {
      final row = await client
          .from('diaries')
          .update({
            ...values,
            'corrected_content': null,
            'correction_notes': null,
            'content_furigana': null,
            'corrected_content_furigana': null,
          })
          .eq('id', diaryId)
          .eq('user_id', userId)
          .or('feedback_status.is.null,feedback_status.not.in.(pending,processing)')
          .select('id')
          .single();
      return row['id'].toString();
    }

    final date = payload.date;
    final row = await client
        .from('diaries')
        .insert({
          ...values,
          'user_id': userId,
          'created_at': DateTime(date.year, date.month, date.day)
              .toUtc()
              .toIso8601String(),
        })
        .select('id')
        .single();
    return row['id'].toString();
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
              event: PostgresChangeEvent.update,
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
