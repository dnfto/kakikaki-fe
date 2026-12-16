import 'package:injectable/injectable.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/network/base_repository.dart';
import 'package:kakikaki/features/diary/data/mapper/diary_recommendation_mapper.dart';
import 'package:kakikaki/features/diary/data/source/diary_recommendation_remote_data_source.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_order.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_recommendation_repository.dart';

@Injectable(as: DiaryRecommendationRepository)
class DiaryRecommendationRepositoryImpl extends BaseRepository
    implements DiaryRecommendationRepository {
  DiaryRecommendationRepositoryImpl(this._dataSource)
      : super('diary/recommendations');

  final DiaryRecommendationRemoteDataSource _dataSource;

  @override
  Future<List<DiaryRecommendationItem>> fetchRecommendationsByDiaryId({
    required String diaryId,
    bool forOfflineFeedback = false,
  }) async {
    Future<List<DiaryRecommendationItem>> load() async {
      final rows = await _dataSource.fetchRecommendations(diaryId);
      final languageCode = getIt.isRegistered<GlobalBloc>()
          ? getIt<GlobalBloc>().state.languageCode
          : 'ko';
      return orderDiaryRecommendations(
        mapDiaryRecommendations(rows, languageCode: languageCode),
        forOfflineFeedback: forOfflineFeedback,
      );
    }

    final items = await load();
    if (forOfflineFeedback &&
        items.isEmpty &&
        await _dataSource.fillMissingOfflineRecommendations(diaryId)) {
      return load();
    }
    return items;
  }
}
