import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';

/// 일기 CRUD 관련 Repository 인터페이스
abstract class DiaryRepository {
  /// 사용자가 작성한 일기의 날짜 목록 조회
  Future<Set<DateTime>> getWrittenDates({required String userId});

  /// 특정 날짜의 일기 조회 (없으면 null)
  Future<DiaryListItem?> getDiaryByDate({
    required String userId,
    required DateTime date,
  });

  /// 일기 삭제
  Future<void> deleteDiary({
    required String diaryId,
    required String userId,
  });

  String? get currentUserId;

  Future<List<DiaryListItem>> getDiaries({required String userId});

  Future<Set<String>> getProcessingDiaryIds({required String userId});

  Future<DiaryListItem?> getLatestDiary({required String userId});

  Future<List<SharedDiary>> getSharedDiaries({SharedDiary? before, int? limit});

  Future<DiaryFeedbackResult?> getSharedDiaryFeedback(String diaryId);

  Future<DiaryListItem> getDiary(String diaryId);

  Future<bool> getDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
  });

  Future<bool> setDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
    required bool shared,
  });

  Future<String> saveWithoutFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  });

  Future<String> submitForFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  });

  Future<String> saveLocalFeedback(
    DiaryWritePayload payload,
    LocalDiaryFeedback feedback, {
    required String languageCode,
    required String requestId,
  });

  /// Watches owned diary inserts and updates. Emits null when the subscription
  /// is ready so consumers can reconcile changes before Realtime connected.
  Stream<DiaryListItem?> watchUpdates({String? diaryId});
}
