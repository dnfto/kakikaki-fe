import 'package:injectable/injectable.dart';
import 'package:kakikaki/features/vocabulary/data/source/vocabulary_detail_remote_data_source.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_detail_info.dart';
import 'package:kakikaki/features/vocabulary/domain/repository/vocabulary_detail_repository.dart';

@Injectable(as: VocabularyDetailRepository)
class VocabularyDetailRepositoryImpl implements VocabularyDetailRepository {
  VocabularyDetailRepositoryImpl(this._dataSource);

  final VocabularyDetailRemoteDataSource _dataSource;

  final Map<String, VocabularyDetailInfo> _detailCache = {};

  @override
  Future<VocabularyDetailInfo?> fetchDetailById(
    int id, {
    String? userId,
    VocabularyType type = VocabularyType.word,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '${userId ?? ''}_${type.name}_$id';
    if (!forceRefresh && _detailCache.containsKey(cacheKey)) {
      return _detailCache[cacheKey];
    }

    final result =
        await _dataSource.fetchDetailById(id, userId: userId, type: type);
    // A temporary catalog miss should not persist for the entire session.
    if (result != null &&
        (type == VocabularyType.grammar || result.examples.isNotEmpty)) {
      _detailCache[cacheKey] = result;
    } else {
      _detailCache.remove(cacheKey);
    }
    return result;
  }
}
