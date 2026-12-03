import 'dart:convert';

class LocalDiaryFeedback {
  const LocalDiaryFeedback({
    required this.corrected,
    required this.reason,
    required this.terms,
    this.originalFurigana,
    this.correctedFurigana,
  });

  final String corrected;
  final String reason;
  final List<String> terms;
  final String? originalFurigana;
  final String? correctedFurigana;

  factory LocalDiaryFeedback.fromNativeResponse(
    Object? response, {
    String? original,
    bool allowPlainText = false,
  }) {
    if (response is Map) {
      return LocalDiaryFeedback.fromJson(response, original: original);
    }
    if (response is String) {
      for (final object in _jsonObjects(response)) {
        try {
          return LocalDiaryFeedback.fromJson(
            jsonDecode(object) as Map<String, dynamic>,
            original: original,
          );
        } on FormatException {
          // A model can include an example or prose before the actual result.
        }
      }
      if (allowPlainText) {
        final match = _plainTextFields.firstMatch(response.trim());
        if (match != null) {
          return LocalDiaryFeedback.fromJson({
            'corrected': match.group(1),
            'reason': match.group(2),
          });
        }
      }
    }
    throw const FormatException('Invalid local diary feedback');
  }

  static final _plainTextFields = RegExp(
    r'^CORRECTED:[ \t]*([\s\S]+?)\r?\nREASON:[ \t]*([\s\S]+)$',
    caseSensitive: false,
  );

  factory LocalDiaryFeedback.fromJson(
    Map<dynamic, dynamic> data, {
    String? original,
  }) {
    final corrected = _requiredText(data['corrected']);
    return LocalDiaryFeedback(
      corrected: corrected,
      reason: _requiredText(data['reason']),
      terms: (data['terms'] is List ? data['terms'] as List : const [])
          .whereType<String>()
          .map((term) => term.trim())
          .where((term) => term.isNotEmpty && term.runes.length <= 100)
          .toSet()
          .take(3)
          .toList(),
      originalFurigana: _validFurigana(data['originalFurigana'], original),
      correctedFurigana: _validFurigana(data['correctedFurigana'], corrected),
    );
  }

  static final _rubySpan = RegExp(r'\[([^\]]+)\]\(([^)]+)\)');
  static final _kanji = RegExp(r'^\p{Script=Han}+$', unicode: true);
  static final _hiragana = RegExp(r'^[\p{Script=Hiragana}ー]+$', unicode: true);

  static String? _validFurigana(Object? value, String? plain) {
    if (plain == null || value is! String || value.length > 16000) return null;
    var hasRuby = false;
    var valid = true;
    final stripped = value.replaceAllMapped(_rubySpan, (match) {
      hasRuby = true;
      final base = match[1]!;
      valid = valid && _kanji.hasMatch(base) && _hiragana.hasMatch(match[2]!);
      return base;
    });
    return valid && hasRuby && stripped == plain ? value : null;
  }

  static String _requiredText(Object? value) {
    final text = value is String ? value.trim() : '';
    if (text.isEmpty || text.runes.length > 4000) {
      throw const FormatException('Invalid local diary feedback field');
    }
    return text;
  }

  // Honor braces and escaped quotes inside JSON strings.
  static Iterable<String> _jsonObjects(String text) sync* {
    var start = 0;
    var depth = 0;
    var quoted = false;
    var escaped = false;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (depth == 0) {
        if (char == '{') {
          start = i;
          depth = 1;
        }
        continue;
      }
      if (quoted) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          quoted = false;
        }
      } else if (char == '"') {
        quoted = true;
      } else if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth == 0) yield text.substring(start, i + 1);
      }
    }
  }
}
