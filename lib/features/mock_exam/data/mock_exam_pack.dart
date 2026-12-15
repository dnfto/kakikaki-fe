import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/utils/supabase_utils.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';
import 'package:kakikaki/features/mock_exam/data/practice_exams.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';
import 'package:sqflite/sqflite.dart';

/// Immutable curated exam release. V1 is deliberately not loaded: its bulk
/// translation/definition drills are not representative practice exams.
/// Its file and attempt records remain untouched for compatibility.
class MockExamPack {
  MockExamPack({
    Future<File> Function()? file,
    Future<Uint8List> Function()? download,
    Future<File> Function(JLPTLevel)? categoryFile,
    Future<Uint8List> Function(JLPTLevel)? categoryDownload,
  })  : _fileOverride = file,
        _downloadOverride = download,
        _categoryFileOverride = categoryFile,
        _categoryDownloadOverride = categoryDownload;

  final Future<File> Function()? _fileOverride;
  final Future<Uint8List> Function()? _downloadOverride;
  final Future<File> Function(JLPTLevel)? _categoryFileOverride;
  final Future<Uint8List> Function(JLPTLevel)? _categoryDownloadOverride;

  static const version = 2;
  static const filename = 'mock-exams-v$version.json';
  static const maxBytes = 32 * 1024 * 1024;

  static String categoryCode(JLPTLevel level) =>
      level == JLPTLevel.etc ? 'CSAT_JAPANESE' : level.nameString;

  static String filenameFor(JLPTLevel level) {
    final suffix =
        level == JLPTLevel.etc ? 'csat' : level.nameString.toLowerCase();
    return 'mock-exams-v$version-$suffix.json';
  }

  Future<File> _file([JLPTLevel? level]) async {
    if (level != null && _categoryFileOverride != null) {
      return _categoryFileOverride(level);
    }
    if (_fileOverride != null) {
      final file = await _fileOverride();
      return level == null
          ? file
          : File('${file.parent.path}/${filenameFor(level)}');
    }
    final name = level == null ? filename : filenameFor(level);
    return File('${await getDatabasesPath()}/$name');
  }

  /// Retain an already installed full current-version pack. Otherwise read the
  /// separately installed categories. One damaged file must not prevent use
  /// of the other valid categories.
  Future<List<MockExam>> load() async {
    Object? failure;
    try {
      final full = await _readInstalled();
      if (full.isNotEmpty) return full;
    } catch (error) {
      failure = error;
    }

    final installed = <MockExam>[];
    for (final level in JLPTLevel.values) {
      try {
        installed.addAll(await _readInstalled(level));
      } catch (error) {
        failure ??= error;
      }
    }
    if (installed.isEmpty && failure != null) {
      throw DictionaryFailure.fromRequest(failure,
          fallback: DictionaryFailure.invalidPack);
    }
    return installed;
  }

  Future<List<MockExam>> _readInstalled([JLPTLevel? level]) async {
    final file = await _file(level);
    if (!await file.exists()) return const [];
    if (await file.length() > maxBytes) throw DictionaryFailure.invalidPack;
    return compute(_decodeText, (await file.readAsString(), level));
  }

  /// A category install replaces only that category's file. The existing full
  /// install entry point is retained for clients and tests using a full pack.
  Future<List<MockExam>> install({JLPTLevel? level}) async {
    try {
      final bytes = level == null && _downloadOverride != null
          ? await _downloadOverride()
          : level != null && _categoryDownloadOverride != null
              ? await _categoryDownloadOverride(level)
              : await _download(level);
      if (bytes.isEmpty || bytes.length > maxBytes) {
        throw DictionaryFailure.invalidPack;
      }
      final exams = await compute(_decodeBytes, (bytes, level));
      final file = await _file(level);
      final dir = await file.parent.create(recursive: true);
      final staging = await dir.createTemp('.mock-exam-');
      final name = level == null ? filename : filenameFor(level);
      try {
        final candidate = await File('${staging.path}/$name')
            .writeAsBytes(bytes, flush: true);
        await candidate.rename(file.path);
      } finally {
        await staging.delete(recursive: true);
      }
      return exams;
    } catch (error) {
      throw DictionaryFailure.fromRequest(error,
          fallback: DictionaryFailure.downloadFailed);
    }
  }

  static List<MockExam> _decodeText((String, JLPTLevel?) input) =>
      decode(input.$1, level: input.$2);

  static List<MockExam> _decodeBytes((Uint8List, JLPTLevel?) input) {
    try {
      return decode(utf8.decode(input.$1), level: input.$2);
    } on FormatException {
      throw DictionaryFailure.invalidPack;
    }
  }

  Future<Uint8List> _download(JLPTLevel? level) async {
    final client = SupabaseUtils.getClientOrNull();
    if (client == null) throw DictionaryFailure.serverUnavailable;
    final userId = client.auth.currentSession?.user.id;
    if (userId == null) throw DictionaryFailure.signInRequired;
    final status = await (level == null
            ? client.rpc<String>('mock_exam_pack_status',
                params: {'p_version': version})
            : client.rpc<String>('mock_exam_category_pack_status', params: {
                'p_version': version,
                'p_category': categoryCode(level),
              }))
        .timeout(const Duration(seconds: 15));
    if (client.auth.currentSession?.user.id != userId) {
      throw DictionaryFailure.signInRequired;
    }
    final failure = DictionaryFailure.forPackStatus(status);
    if (failure != null) throw failure;
    final bytes = await client.storage
        .from('mock-exam-packs')
        .download(level == null ? filename : filenameFor(level))
        .timeout(const Duration(seconds: 90));
    if (client.auth.currentSession?.user.id != userId) {
      throw DictionaryFailure.signInRequired;
    }
    return bytes;
  }

  static List<MockExam> decode(String contents, {JLPTLevel? level}) {
    try {
      final root = jsonDecode(contents) as Map;
      if (root['version'] != version ||
          root['kind'] != 'curated-original' ||
          root['category'] != (level == null ? null : categoryCode(level))) {
        throw const FormatException('version/category');
      }
      final seen = {for (final exam in practiceExams) (exam.level, exam.round)};
      final prompts = <(String, String, String)>{};
      final exams = <MockExam>[];
      for (final raw in root['exams'] as List) {
        final levelCode = raw['level'] as String;
        final examLevel = JLPTLevel.fromString(levelCode);
        final isCsat = levelCode == 'CSAT_JAPANESE';
        final round = raw['round'] as int;
        if ((!isCsat &&
                (examLevel == JLPTLevel.etc ||
                    levelCode != examLevel.nameString)) ||
            (level != null && level != examLevel) ||
            round <= MockExam.revisedRoundOffset ||
            !seen.add((examLevel, round))) {
          throw const FormatException('round');
        }
        final questions = <MockExamQuestion>[];
        for (final q in raw['questions'] as List) {
          final options = (q['options'] as List).cast<String>();
          final answer = q['correctOption'] as int;
          final explanation = q['explanation'] as Map;
          final prompt = (q['prompt'] as String).trim();
          final passage = (q['passage'] as String?)?.trim();
          if (options.length != (isCsat ? 5 : 4) ||
              options.map((s) => s.trim()).toSet().length != options.length ||
              options.any((s) => s.trim().isEmpty) ||
              answer < 0 ||
              answer >= options.length ||
              prompt.isEmpty ||
              !prompts.add((
                prompt,
                passage ?? '',
                (options.toList()..sort()).join('\u0000')
              )) ||
              ['ko', 'en', 'ja'].any((k) =>
                  explanation[k] is! String ||
                  (explanation[k] as String).trim().isEmpty)) {
            throw const FormatException('question');
          }
          questions.add(MockExamQuestion(
              skill: MockExamSkill.values.byName(q['skill'] as String),
              prompt: prompt,
              passage: passage,
              options: options,
              correctOption: answer,
              explanation: (
                ko: explanation['ko'] as String,
                en: explanation['en'] as String,
                ja: explanation['ja'] as String
              )));
        }
        final counts = {
          for (final skill in MockExamSkill.values)
            skill: questions.where((q) => q.skill == skill).length,
        };
        if (questions.length != (isCsat ? 30 : 25) ||
            (isCsat
                ? counts.values.any((n) => n < 5)
                : counts[MockExamSkill.vocabulary] != 8 ||
                    counts[MockExamSkill.grammar] != 9 ||
                    counts[MockExamSkill.reading] != 8) ||
            questions.any((q) =>
                q.skill == MockExamSkill.reading &&
                (q.passage == null || q.passage!.isEmpty))) {
          throw const FormatException('skills');
        }
        exams.add(
            MockExam(level: examLevel, round: round, questions: questions));
      }
      final requiredLevels = level == null ? JLPTLevel.values : [level];
      if (requiredLevels.any(
          (level) => exams.where((exam) => exam.level == level).length < 4)) {
        throw const FormatException('incomplete catalog');
      }
      return exams;
    } catch (_) {
      throw DictionaryFailure.invalidPack;
    }
  }
}
