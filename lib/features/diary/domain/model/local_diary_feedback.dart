import 'dart:convert';

import 'package:kakikaki/features/diary/domain/model/spelling_feedback_item.dart';

typedef LocalDiaryRecommendation = ({
  String type,
  String word,
  String reading,
  String pos
});

class LocalDiaryFeedback {
  const LocalDiaryFeedback({
    required this.corrected,
    required this.reason,
    required this.terms,
    this.originalFurigana,
    this.correctedFurigana,
    this.spellingFeedback = const [],
    this.recommendations = const [],
  });

  final String corrected;
  final String reason;
  final List<String> terms;
  final String? originalFurigana;
  final String? correctedFurigana;
  final List<SpellingFeedbackItem> spellingFeedback;
  final List<LocalDiaryRecommendation> recommendations;

  LocalDiaryFeedback withExplanationsIn(
    String languageCode, {
    required String fallbackReason,
  }) {
    final localizedNotes = spellingFeedback
        .where((note) => _matchesExplanationLanguage(note.reason, languageCode))
        .toList();
    final localizedReason = _matchesExplanationLanguage(reason, languageCode)
        ? reason
        : localizedNotes.firstOrNull?.reason ?? fallbackReason;
    return LocalDiaryFeedback(
      corrected: corrected,
      reason: localizedReason,
      terms: terms,
      originalFurigana: originalFurigana,
      correctedFurigana: correctedFurigana,
      spellingFeedback: localizedNotes,
      recommendations: recommendations,
    );
  }

  static final _quotedExample = RegExp(
    r'「[^」]*」|『[^』]*』|“[^”]*”|‘[^’]*’|"[^"\n]*"|`[^`\n]*`',
  );
  static final _letters = RegExp(r'\p{L}', unicode: true);
  static final _hangul = RegExp(r'\p{Script=Hangul}', unicode: true);
  static final _latinWord = RegExp(r'\p{Script=Latin}{2,}', unicode: true);

  static bool _matchesExplanationLanguage(String explanation, String language) {
    // Explanations can quote Japanese while the surrounding prose is localized.
    final unquoted = explanation.replaceAll(_quotedExample, ' ');
    final prose = _letters.hasMatch(unquoted) ? unquoted : explanation;
    final hasHangul = _hangul.hasMatch(prose);
    final hasKana = _kana.hasMatch(prose);
    return switch (language) {
      'ko' => hasHangul,
      'ja' => !hasHangul &&
          (hasKana ||
              (_japanese.hasMatch(prose) && !_latinWord.hasMatch(prose))),
      'en' => !hasHangul &&
          _latinWord.hasMatch(prose) &&
          (!hasKana || _latinWord.allMatches(prose).take(2).length == 2),
      _ => true,
    };
  }

  factory LocalDiaryFeedback.fromNativeResponse(
    Object? response, {
    String? original,
    bool allowPlainText = false,
    bool allowUnlabelledCorrection = false,
    String? fallbackReason,
  }) {
    LocalDiaryFeedback? readFeedback(Map? fields) {
      if (fields == null) return null;
      final corrected = fields['corrected'] ?? fields['corrected_text'];
      if (corrected is! String ||
          !_japanese.hasMatch(corrected) ||
          _hasLeakedNewline(corrected, original)) {
        return null;
      }
      try {
        return LocalDiaryFeedback.fromJson(fields, original: original);
      } on FormatException {
        final reason = fields['reason'];
        if (fallbackReason != null &&
            (reason == null || (reason is String && reason.trim().isEmpty)) &&
            _isPlainCorrection(corrected, original)) {
          return LocalDiaryFeedback.fromJson(
            {...fields, 'reason': fallbackReason},
            original: original,
          );
        }
        return null;
      }
    }

    if (response is Map) {
      if (readFeedback(response) case final feedback?) return feedback;
    }
    if (response is String) {
      final text = _stripFence(response);
      final objects = _jsonObjects(text).toList();
      for (final object in objects) {
        if (readFeedback(_decodeObject(object.text)) case final feedback?) {
          return feedback;
        }
      }

      // A model can finish the useful fields before running out of room for
      // annotations. Decode only a complete prefix of the outer JSON object.
      for (final object in objects) {
        final json = object.text;
        if (readFeedback(_decodeObject('$json}')) case final feedback?) {
          return feedback;
        }
        for (final comma in object.commas.reversed) {
          final tail = json.substring(comma + 1).trimLeft();
          if (tail.isNotEmpty &&
              tail != '}' &&
              !_optionalJsonField.hasMatch(tail)) {
            continue;
          }
          final prefix = '${json.substring(0, comma)}}';
          if (readFeedback(_decodeObject(prefix)) case final feedback?) {
            return feedback;
          }
        }
      }

      if (allowPlainText || allowUnlabelledCorrection) {
        final correctedLabel = _correctedLabel.firstMatch(text);
        if (correctedLabel != null) {
          final body = text.substring(correctedLabel.end);
          final reasonLabel = _reasonLabel.firstMatch(body);
          final corrected = _stripFence(body.substring(0, reasonLabel?.start));
          final reason = reasonLabel == null
              ? null
              : _stripFence(body.substring(reasonLabel.end));
          if (readFeedback({'corrected': corrected, 'reason': reason})
              case final feedback?) {
            return feedback;
          }
        } else if (allowUnlabelledCorrection &&
            fallbackReason != null &&
            _isPlainCorrection(text, original)) {
          return LocalDiaryFeedback.fromJson(
            {'corrected': text, 'reason': fallbackReason},
            original: original,
          );
        }
      }
    }
    throw const FormatException('Invalid local diary feedback');
  }

  static final _optionalJsonField = RegExp(
    r'^"(?:originalFurigana|correctedFurigana|content_furigana|'
    r'corrected_content_furigana|spellingFeedback|spelling_feedback|'
    r'recommendations|terms)"\s*(?::|$)',
  );
  static final _openingFence = RegExp(r'^(?:`{3,}|~{3,})[^\r\n]*\r?\n');
  static final _closingFence = RegExp(r'\r?\n[ \t]*(?:`{3,}|~{3,})[ \t]*$');

  static String _stripFence(String raw) {
    final text = raw.trim();
    if (!_openingFence.hasMatch(text) || !_closingFence.hasMatch(text)) {
      return text;
    }
    return text
        .replaceFirst(_openingFence, '')
        .replaceFirst(_closingFence, '')
        .trim();
  }

  static final _correctedLabel = _labelPattern(
    r'corrected(?:[ _](?:text|diary))?|revised (?:text|diary)|correction|'
    r'교정문|교정된 일기|교정 결과|수정문|수정된 일기|첨삭문|'
    r'修正文|修正後(?:の(?:日記|文章))?|修正した日記|訂正文|'
    r'添削(?:後(?:の(?:日記|文章))?|結果)|校正(?:文|後(?:の日記)?)',
  );
  static final _reasonLabel = _labelPattern(
    r'(?:correction )?reason|explanation|'
    r'(?:수정|교정|첨삭) 이유|이유|설명|'
    r'(?:修正|訂正|添削|校正)(?:の)?理由|理由|解説|説明',
  );

  static RegExp _labelPattern(String labels) => RegExp(
        r'^[ \t]*(?:#{1,6}[ \t]+)?(?:[-+][ \t]+|\d{1,2}[.)][ \t]+)?'
        r'(?:\*\*|__|`|【|\[)?'
        '(?:$labels)'
        r'(?:\*\*|__|`|】|\])?[ \t]*(?:[:：][ \t]*(?:\*\*|__|`)?[ \t]*|(?=\r?$))',
        caseSensitive: false,
        multiLine: true,
      );

  static Map? _decodeObject(String text) {
    try {
      final decoded = jsonDecode(text);
      return decoded is Map ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  // The final attempt can return diary text alone. Require a plausible body
  // so a refusal, partial response, or echoed prompt is still a failure.
  static bool _isPlainCorrection(String text, String? original) {
    final candidate = text.trim();
    final source = original?.trim();
    if (candidate.isEmpty ||
        candidate.replaceAll(_whitespace, '') ==
            source?.replaceAll(_whitespace, '') ||
        !_kana.hasMatch(candidate) ||
        _hasLeakedNewline(candidate, source) ||
        _responseScaffolding.hasMatch(candidate) ||
        _correctedLabel.hasMatch(candidate) ||
        _reasonLabel.hasMatch(candidate)) {
      return false;
    }
    if (source == null) return true;
    return candidate.runes.length * 2 >= source.runes.length &&
        _nonemptyLineCount(candidate) >= _nonemptyLineCount(source) &&
        (!_endOfSentence.hasMatch(source) ||
            _endOfSentence.hasMatch(candidate));
  }

  static int _nonemptyLineCount(String text) =>
      text.split('\n').where((line) => line.trim().isNotEmpty).length;

  static bool _hasLeakedNewline(String text, String? original) =>
      _escapedNewline.hasMatch(text) &&
      (original == null || !_escapedNewline.hasMatch(original));

  static final _whitespace = RegExp(r'\s+');
  static final _escapedNewline = RegExp(r'\\(?:n|r|\r?\n)');
  static final _kana =
      RegExp(r'[\p{Script=Hiragana}\p{Script=Katakana}]', unicode: true);
  static final _endOfSentence = RegExp(r'[。.!？！?][」』）〉》】]*$');
  static final _responseScaffolding = RegExp(
    r'^[ \t]*(?:[\[\]{}"<]|#{1,6}[ \t]|`{3,}|~{3,}|'
    r'(?:diary|original|input|output|user|assistant|system|'
    r'original diary|원문|원래 일기|原文|元の日記)[ \t]*[:：]|'
    r'(?:sure\b|here (?:is|are)\b|here.s\b|you are\b|ignore\b|return\b|'
    r'i (?:can.t|cannot|am unable)\b)|'
    r'(?:아래는|다음은)[^\r\n]*(?:교정|수정)|'
    r'(?:以下|次)[^\r\n]*(?:添削|修正|訂正|校正)|'
    r'(?:申し訳|すみません)[^\r\n]*(?:できません|難しい)|'
    r'(?:お手伝いできません|この(?:リクエスト|依頼)(?:には|に)対応できません)|'
    r'(?:文法|助詞|誤字|表現|文章|日記)[^\r\n]{0,12}'
    r'(?:添削|修正|訂正|校正|調整)しました[。.!！]?[ \t]*$)',
    caseSensitive: false,
    multiLine: true,
  );

  factory LocalDiaryFeedback.fromJson(
    Map<dynamic, dynamic> data, {
    String? original,
  }) {
    final corrected =
        _requiredText(data['corrected'] ?? data['corrected_text']);
    final notes = _validSpellingFeedback(
        data['spellingFeedback'] ?? data['spelling_feedback'],
        original,
        corrected);
    final recommendations = _validRecommendations(data['recommendations']);
    final suppliedTerms = data['terms'];
    return LocalDiaryFeedback(
      corrected: corrected,
      reason: _requiredText(_summary(data['reason'], notes)),
      terms: {
        for (final item in recommendations)
          if (item.type == 'word') item.word,
        if (suppliedTerms is List)
          for (final term
              in suppliedTerms.whereType<String>().map((s) => s.trim()))
            if (term.isNotEmpty && term.runes.length <= 100) term,
      }.take(3).toList(),
      originalFurigana: _validFurigana(
          data['originalFurigana'] ?? data['content_furigana'], original),
      correctedFurigana: _validFurigana(
          data['correctedFurigana'] ?? data['corrected_content_furigana'],
          corrected),
      spellingFeedback: notes,
      recommendations: recommendations,
    );
  }

  static Object? _summary(Object? summary, List<SpellingFeedbackItem> notes) {
    if (summary is String &&
        summary.trim().isNotEmpty &&
        summary.runes.length <= 4000) {
      return summary;
    }
    return notes.isEmpty ? summary : notes.first.reason;
  }

  static List<SpellingFeedbackItem> _validSpellingFeedback(
      Object? value, String? original, String corrected) {
    if (value is! List || original == null || original == corrected) {
      return const [];
    }
    final seen = <(String, String)>{};
    final notes = <SpellingFeedbackItem>[];
    for (final row in value.whereType<Map>()) {
      final before = row['original'];
      final after = row['corrected'];
      final reason = row['reason'];
      if (before is! String || after is! String || reason is! String) continue;
      final from = before.trim();
      final to = after.trim();
      final explanation = reason.trim();
      if (from == to ||
          explanation.isEmpty ||
          from.runes.length > 1000 ||
          to.runes.length > 1000 ||
          explanation.runes.length > 1000 ||
          !original.contains(from) ||
          !corrected.contains(to) ||
          !seen.add((from, to))) {
        continue;
      }
      notes.add(SpellingFeedbackItem(
          original: from, corrected: to, reason: explanation));
      if (notes.length == 5) break;
    }
    return notes;
  }

  static final _recommendationSpelling = RegExp(
    r'^[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}々〆ー・〜…/()。、]+$',
    unicode: true,
  );
  static final _japanese = RegExp(
      r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}]',
      unicode: true);
  static final _patternPrefix = RegExp(r'^[〜～~]+');
  static const _positions = {
    'noun',
    'verb',
    'adj',
    'adv',
    'pron',
    'particle',
    'intj',
    'conj',
    'phrase',
    'name',
    'prefix',
    'suffix',
    'counter',
    'num',
    'etc',
  };

  static List<LocalDiaryRecommendation> _validRecommendations(Object? value) {
    if (value is! List) return const [];
    final entries = <LocalDiaryRecommendation>[];
    final seen = <(String, String)>{};
    for (final row in value.whereType<Map>()) {
      final type = row['type'];
      final spelling = row['word'];
      if (type is! String ||
          (type != 'word' && type != 'grammar') ||
          spelling is! String) {
        continue;
      }
      final bare = spelling.trim().replaceFirst(_patternPrefix, '');
      if (bare.runes.length > 80 ||
          !_recommendationSpelling.hasMatch(bare) ||
          !_japanese.hasMatch(bare)) {
        continue;
      }
      final word = type == 'grammar' ? '〜$bare' : bare;
      if (!seen.add((type, word))) continue;
      final rawReading = row['reading'];
      final kana = rawReading is String
          ? rawReading.trim().replaceFirst(_patternPrefix, '')
          : '';
      final reading =
          kana.runes.length <= 100 && _hiragana.hasMatch(kana) ? kana : '';
      final rawPos = row['pos'];
      final pos =
          type == 'word' && rawPos is String && _positions.contains(rawPos)
              ? rawPos
              : 'etc';
      entries.add((type: type, word: word, reading: reading, pos: pos));
      if (entries.length == 5) break;
    }
    return entries;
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
  static Iterable<({String text, List<int> commas})> _jsonObjects(
    String text,
  ) sync* {
    var start = 0;
    var depth = 0;
    var arrays = 0;
    var commas = <int>[];
    var quoted = false;
    var escaped = false;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (depth == 0) {
        if (char == '{') {
          start = i;
          depth = 1;
          arrays = 0;
          commas = <int>[];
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
        if (depth == 0) {
          yield (text: text.substring(start, i + 1), commas: commas);
        }
      } else if (char == '[') {
        arrays++;
      } else if (char == ']') {
        arrays--;
      } else if (char == ',' && depth == 1 && arrays == 0) {
        commas.add(i - start);
      }
    }
    if (depth != 0) {
      final fragment = text.substring(start).replaceFirst(_closingFence, '');
      yield (text: fragment, commas: commas);
    }
  }
}
