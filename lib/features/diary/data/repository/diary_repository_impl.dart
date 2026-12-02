import 'package:injectable/injectable.dart';
import 'package:kakikaki/core/network/base_repository.dart';
import 'package:kakikaki/features/diary/data/source/diary_remote_data_source.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_write_payload.dart';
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
  Future<DiaryListItem> getDiary(String diaryId) =>
      _dataSource.getDiary(diaryId);

  @override
  Future<String> submitForFeedback(
    DiaryWritePayload payload, {
    required String languageCode,
  }) =>
      _dataSource.submitForFeedback(payload, languageCode: languageCode);

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      _dataSource.watchUpdates(diaryId: diaryId);
}
