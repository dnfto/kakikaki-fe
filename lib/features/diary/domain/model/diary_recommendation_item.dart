import 'package:freezed_annotation/freezed_annotation.dart';

import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/domain/model/part_of_speech.dart';

part 'diary_recommendation_item.freezed.dart';
part 'diary_recommendation_item.g.dart';

class _PartOfSpeechConverter implements JsonConverter<PartOfSpeech, dynamic> {
  const _PartOfSpeechConverter();

  @override
  PartOfSpeech fromJson(dynamic json) =>
      PartOfSpeech.fromString((json ?? '').toString());

  @override
  dynamic toJson(PartOfSpeech object) => object.code;
}

class _JLPTLevelConverter implements JsonConverter<JLPTLevel, dynamic> {
  const _JLPTLevelConverter();

  @override
  JLPTLevel fromJson(dynamic json) =>
      JLPTLevel.fromString((json ?? '').toString());

  @override
  dynamic toJson(JLPTLevel object) => object.nameString;
}

@freezed
class DiaryRecommendationItem with _$DiaryRecommendationItem {
  const factory DiaryRecommendationItem({
    @Default('word') String type,
    required String word,
    required String reading,
    String? ruby,
    @_PartOfSpeechConverter() required PartOfSpeech pos,
    required String meaningTranslated,
    required String connection,
    required String exampleJp,
    required String exampleTranslated,
    required String exampleEn,
    @Default([]) List<Map<String, dynamic>> examples,
    @_JLPTLevelConverter() required JLPTLevel level,
  }) = _DiaryRecommendationItem;

  factory DiaryRecommendationItem.fromJson(Map<String, dynamic> json) =>
      _$DiaryRecommendationItemFromJson(json);
}
