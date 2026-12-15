import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/network/base_repository.dart';
import 'package:kakikaki/features/diary/data/source/diary_remote_data_source.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/domain/model/local_diary_feedback.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';

@Injectable(as: DiaryRepository)
class DiaryRepositoryImpl extends BaseRepository implements DiaryRepository {
  DiaryRepositoryImpl(this._dataSource) : super('diary');

  final DiaryRemoteDataSource _dataSource;

  @override
  Future<Set<DateTime>> getWrittenDates({required String userId}) =>
      _dataSource.getWrittenDates(userId: userId);

  @override
  Future<DiaryListItem?> getDiaryByDate({
    required String userId,
    required DateTime date,
  }) =>
      _dataSource.getDiaryByDate(userId: userId, date: date);

  @override
  Future<void> deleteDiary({
    required String diaryId,
    required String userId,
  }) =>
      _dataSource.deleteDiary(diaryId: diaryId, userId: userId);

  @override
  String? get currentUserId => _dataSource.currentUserId;

  @override
  Future<List<DiaryListItem>> getDiaries({required String userId}) =>
      _dataSource.getDiaries(userId: userId);

  @override
  Future<Set<String>> getProcessingDiaryIds({required String userId}) =>
      _dataSource.getProcessingDiaryIds(userId: userId);

  @override
  Future<DiaryListItem?> getLatestDiary({required String userId}) =>
      _dataSource.getLatestDiary(userId: userId);

  @override
  Future<List<SharedDiary>> getSharedDiaries(
          {SharedDiary? before, int? limit}) =>
      _dataSource.getSharedDiaries(before: before, limit: limit);

  @override
  Future<DiaryFeedbackResult?> getSharedDiaryFeedback(String diaryId) =>
      _dataSource.getSharedDiaryFeedback(diaryId);

  @override
  Future<DiaryListItem> getDiary(String diaryId) =>
      _dataSource.getDiary(diaryId);

  @override
  Future<bool> getDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
  }) =>
      _dataSource.getDiaryFeedbackSharing(diaryId: diaryId, userId: userId);

  @override
  Future<bool> setDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
    required bool shared,
  }) =>
      _dataSource.setDiaryFeedbackSharing(
        diaryId: diaryId,
        userId: userId,
        shared: shared,
      );

  @override
  Future<String> saveWithoutFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  }) =>
      _dataSource.saveWithoutFeedback(payload,
          languageCode: languageCode, requestId: requestId);

  @override
  Future<String> submitForFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
    required String requestId,
  }) =>
      _dataSource.submitForFeedback(
        payload,
        languageCode: languageCode,
        requestId: requestId,
      );

  @override
  Future<String> saveLocalFeedback(
    DiaryWritePayload payload,
    LocalDiaryFeedback feedback, {
    required String languageCode,
    required String requestId,
  }) =>
      _dataSource.saveLocalFeedback(
        payload,
        feedback,
        languageCode: languageCode,
        requestId: requestId,
      );

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      _dataSource.watchUpdates(diaryId: diaryId);
}
