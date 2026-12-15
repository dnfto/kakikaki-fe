class DiaryDraft {
  const DiaryDraft({
    required this.id,
    required this.date,
    required this.content,
    required this.savedAt,
    this.diaryId,
    this.topic = '',
    this.topicKo = '',
    this.useLocalAi = true,
    this.feedbackEnabled,
    this.shareChoice,
  });

  final String id;
  final DateTime date;
  final String content;
  final DateTime savedAt;
  final String? diaryId;
  final String topic;
  final String topicKo;
  final bool useLocalAi;
  final bool? feedbackEnabled;
  final bool? shareChoice;

  factory DiaryDraft.fromJson(Map<String, dynamic> json) => DiaryDraft(
        id: json['id'] as String,
        date: DateTime.parse(json['date'] as String),
        content: json['content'] as String,
        savedAt: DateTime.parse(json['savedAt'] as String),
        diaryId: json['diaryId'] as String?,
        topic: json['topic'] as String? ?? '',
        topicKo: json['topicKo'] as String? ?? '',
        useLocalAi: json['useLocalAi'] as bool? ?? true,
        feedbackEnabled: json['feedbackEnabled'] as bool?,
        shareChoice: json['shareChoice'] as bool?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'content': content,
        'savedAt': savedAt.toUtc().toIso8601String(),
        'diaryId': diaryId,
        'topic': topic,
        'topicKo': topicKo,
        'useLocalAi': useLocalAi,
        'feedbackEnabled': feedbackEnabled,
        'shareChoice': shareChoice,
      };
}
