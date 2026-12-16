import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';

/// Keep the incoming order within each grade, including ties across words
/// and grammar. Offline feedback only shows graded items.
List<DiaryRecommendationItem> orderDiaryRecommendations(
  Iterable<DiaryRecommendationItem> items, {
  required bool forOfflineFeedback,
}) {
  final groups = <JLPTLevel, List<DiaryRecommendationItem>>{};
  for (final item in items) {
    (groups[item.level] ??= []).add(item);
  }
  return [
    ...?groups[JLPTLevel.n2],
    ...?groups[JLPTLevel.n3],
    ...?groups[JLPTLevel.n1],
    ...?groups[JLPTLevel.n4],
    ...?groups[JLPTLevel.n5],
    if (!forOfflineFeedback) ...?groups[JLPTLevel.etc],
  ];
}
