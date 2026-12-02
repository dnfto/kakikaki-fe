class LocalDiaryFeedback {
  const LocalDiaryFeedback({
    required this.corrected,
    required this.reason,
    required this.terms,
  });

  final String corrected;
  final String reason;
  final List<String> terms;

  factory LocalDiaryFeedback.fromJson(Map<String, dynamic> data) {
    final corrected = data['corrected'];
    final reason = data['reason'];
    if (corrected is! String ||
        corrected.trim().isEmpty ||
        reason is! String ||
        reason.trim().isEmpty) {
      throw const FormatException('Incomplete local diary feedback');
    }

    return LocalDiaryFeedback(
      corrected: corrected.trim(),
      reason: reason.trim(),
      terms: (data['terms'] is List ? data['terms'] as List : const [])
          .whereType<String>()
          .map((term) => term.trim())
          .where((term) => term.isNotEmpty)
          .toSet()
          .take(3)
          .toList(),
    );
  }
}
