class SharedDiary {
  const SharedDiary({
    required this.id,
    required this.date,
    required this.content,
    required this.nickname,
  });

  factory SharedDiary.fromJson(Map<String, dynamic> row) => SharedDiary(
        id: row['id'] as String,
        date: DateTime.parse(row['created_at'] as String),
        content: row['content'] as String,
        nickname: row['nickname'] as String?,
      );

  final String id;
  final DateTime date;
  final String content;
  final String? nickname;
}
