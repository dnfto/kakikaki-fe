import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/mock_exam/data/mock_exam_pack.dart';
import 'package:kakikaki/features/mock_exam/domain/mock_exam.dart';
import 'package:kakikaki/features/dictionary/data/dictionary_failure.dart';

Future<List<int>> _releaseBytes() async => gzip.decode(
    await File('supabase/learning/mock-exams-v2.json.gz').readAsBytes());

Map<String, dynamic> _splitRoot(Map<String, dynamic> full, JLPTLevel level) {
  final code = MockExamPack.categoryCode(level);
  return {
    ...full,
    'category': code,
    'exams':
        (full['exams'] as List).where((exam) => exam['level'] == code).toList(),
  };
}

Uint8List _encode(Map<String, dynamic> root) =>
    Uint8List.fromList(utf8.encode(jsonEncode(root)));

void main() {
  test('separate installs request only their category and combine offline',
      () async {
    final directory = await Directory.systemTemp.createTemp('exam-categories');
    addTearDown(() => directory.delete(recursive: true));
    final root =
        jsonDecode(utf8.decode(await _releaseBytes())) as Map<String, dynamic>;
    final requests = <JLPTLevel>[];
    File fullFile() => File('${directory.path}/${MockExamPack.filename}');
    File categoryFile(JLPTLevel level) =>
        File('${directory.path}/${MockExamPack.filenameFor(level)}');
    final pack = MockExamPack(
      file: () async => fullFile(),
      categoryFile: (level) async => categoryFile(level),
      categoryDownload: (level) async {
        requests.add(level);
        return _encode(_splitRoot(root, level));
      },
    );
    expect(await pack.load(), isEmpty);
    final n3 = await pack.install(level: JLPTLevel.n3);
    expect(n3, hasLength(4));
    expect(n3.every((exam) => exam.level == JLPTLevel.n3), isTrue);
    final csat = await pack.install(level: JLPTLevel.etc);
    expect(csat, hasLength(4));
    expect(csat.every((exam) => exam.level == JLPTLevel.etc), isTrue);
    expect(requests, [JLPTLevel.n3, JLPTLevel.etc]);
    expect(await fullFile().exists(), isFalse);
    expect(await categoryFile(JLPTLevel.n3).exists(), isTrue);
    expect(await categoryFile(JLPTLevel.n5).exists(), isFalse);

    // Loading does not fetch data. A newly created pack sees both caches.
    final offline = MockExamPack(file: () async => fullFile());
    final installed = await offline.load();
    expect(installed.map((exam) => exam.level).toSet(),
        {JLPTLevel.n3, JLPTLevel.etc});
    expect(installed, hasLength(8));
    expect(requests, [JLPTLevel.n3, JLPTLevel.etc]);
  });

  test(
      'full current pack remains valid without requesting or duplicating categories',
      () async {
    final directory = await Directory.systemTemp.createTemp('exam-full-v2');
    addTearDown(() => directory.delete(recursive: true));
    final bytes = await _releaseBytes();
    final root = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final full = await File('${directory.path}/${MockExamPack.filename}')
        .writeAsBytes(bytes);
    final split = await File(
            '${directory.path}/${MockExamPack.filenameFor(JLPTLevel.n5)}')
        .writeAsBytes(_encode(_splitRoot(root, JLPTLevel.n5)));
    final pack = MockExamPack(
      file: () async => full,
      download: () async => throw StateError('Must not download on load'),
      categoryDownload: (_) async =>
          throw StateError('Must not download on load'),
    );

    final installed = await pack.load();
    expect(installed, hasLength(24));
    expect(installed.map((e) => (e.level, e.round)).toSet(), hasLength(24));
    expect(await full.readAsBytes(), bytes);
    expect(await split.exists(), isTrue);
  });

  test(
      'damaged caches do not block valid categories and a failed install is atomic',
      () async {
    final directory = await Directory.systemTemp.createTemp('exam-corrupt-v2');
    addTearDown(() => directory.delete(recursive: true));
    final bytes = await _releaseBytes();
    final root = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final full = await File('${directory.path}/${MockExamPack.filename}')
        .writeAsString('bad full pack');
    final n3File = await File(
            '${directory.path}/${MockExamPack.filenameFor(JLPTLevel.n3)}')
        .writeAsString('bad category pack');
    final n5Bytes = _encode(_splitRoot(root, JLPTLevel.n5));
    final n5File = await File(
            '${directory.path}/${MockExamPack.filenameFor(JLPTLevel.n5)}')
        .writeAsBytes(n5Bytes);
    final pack = MockExamPack(
      file: () async => full,
      categoryDownload: (level) async =>
          _encode(_splitRoot(root, JLPTLevel.n4)),
    );
    expect((await pack.load()).map((e) => e.level).toSet(), {JLPTLevel.n5});

    // A valid N4 response is still invalid when the request was N5.
    await expectLater(pack.install(level: JLPTLevel.n5),
        throwsA(DictionaryFailure.invalidPack));
    expect(await n5File.readAsBytes(), n5Bytes);
    expect(await n3File.readAsString(), 'bad category pack');
    expect(await full.readAsString(), 'bad full pack');

    await n5File.delete();
    await expectLater(pack.load(), throwsA(DictionaryFailure.invalidPack));
  });

  test('published split files preserve every exam and have matching checksums',
      () async {
    final root =
        jsonDecode(utf8.decode(await _releaseBytes())) as Map<String, dynamic>;
    final manifest = jsonDecode(
        await File('supabase/learning/manifest.json').readAsString());
    for (final level in JLPTLevel.values) {
      final filename = MockExamPack.filenameFor(level);
      final bytes = gzip
          .decode(await File('supabase/learning/$filename.gz').readAsBytes());
      expect(sha256.convert(bytes).toString(), manifest[filename]['sha256']);
      final text = utf8.decode(bytes);
      expect(jsonDecode(text), _splitRoot(root, level));
      expect(MockExamPack.decode(text, level: level), hasLength(4));
    }
  });

  test('category decode rejects wrong version, missing rounds and mixed levels',
      () async {
    final root =
        jsonDecode(utf8.decode(await _releaseBytes())) as Map<String, dynamic>;
    final n1 = _splitRoot(root, JLPTLevel.n1);
    final n1Text = jsonEncode(n1);
    expect(MockExamPack.decode(n1Text, level: JLPTLevel.n1), hasLength(4));
    expect(() => MockExamPack.decode(n1Text),
        throwsA(DictionaryFailure.invalidPack));
    expect(() => MockExamPack.decode(n1Text, level: JLPTLevel.n3),
        throwsA(DictionaryFailure.invalidPack));
    expect(
        () => MockExamPack.decode(jsonEncode({...n1, 'version': 1}),
            level: JLPTLevel.n1),
        throwsA(DictionaryFailure.invalidPack));
    expect(
        () => MockExamPack.decode(
            jsonEncode(
                {...n1, 'exams': (n1['exams'] as List).take(3).toList()}),
            level: JLPTLevel.n1),
        throwsA(DictionaryFailure.invalidPack));
    final mixed = [
      ...(n1['exams'] as List),
      (_splitRoot(root, JLPTLevel.n3)['exams'] as List).first,
    ];
    expect(
        () => MockExamPack.decode(jsonEncode({...n1, 'exams': mixed}),
            level: JLPTLevel.n1),
        throwsA(DictionaryFailure.invalidPack));
  });

  test('downloads v2 atomically and reads the same rounds offline', () async {
    final directory = await Directory.systemTemp.createTemp('exam-pack-test');
    addTearDown(() => directory.delete(recursive: true));
    final target = File('${directory.path}/${MockExamPack.filename}');
    final bytes = await _releaseBytes();
    var network = true;
    final pack = MockExamPack(
        file: () async => target,
        download: () async => Uint8List.fromList(network ? bytes : [1, 2, 3]));
    expect(await pack.load(), isEmpty);
    final installed = await pack.install();
    network = false;
    await expectLater(pack.install(), throwsA(isA<DictionaryFailure>()));
    expect((await pack.load()).length, installed.length);
    expect(await target.readAsBytes(), bytes);
  });

  test('v2 bank contains balanced original sets for all levels and CSAT',
      () async {
    final bytes = await _releaseBytes();
    final manifest = jsonDecode(
        await File('supabase/learning/manifest.json').readAsString());
    expect(sha256.convert(bytes).toString(),
        manifest[MockExamPack.filename]['sha256']);
    final exams = MockExamPack.decode(utf8.decode(bytes));
    expect(exams.map((e) => e.level).toSet(), JLPTLevel.values.toSet());
    expect(exams.length, greaterThanOrEqualTo(24));
    expect(exams.expand((e) => e.questions).length, greaterThanOrEqualTo(620));
    final identities = <(JLPTLevel, int)>{};
    for (final level in JLPTLevel.values) {
      expect(
          exams.where((e) => e.level == level).length, greaterThanOrEqualTo(4));
    }
    for (final exam in exams) {
      expect(exam.isRevised, isTrue);
      expect(identities.add((exam.level, exam.round)), isTrue);
      final csat = exam.level == JLPTLevel.etc;
      expect(exam.questions.length, csat ? 30 : 25);
      final answerCounts = {for (var i = 0; i < (csat ? 5 : 4); i++) i: 0};
      for (final q in exam.questions) {
        expect(q.options.length, csat ? 5 : 4);
        expect(q.options.toSet().length, q.options.length);
        expect(q.correctOption, inInclusiveRange(0, q.options.length - 1));
        expect(q.explanation.ko.trim().length, greaterThanOrEqualTo(12));
        expect(q.source, isNull);
        if (q.skill == MockExamSkill.reading) {
          expect(q.passage, isNotEmpty);
          expect(q.prompt, isNot(contains('韓国語の単語')));
          expect(q.prompt, isNot(contains('最も近い英語')));
          expect(q.prompt, isNot(contains('最も近い韓国語')));
        }
        answerCounts[q.correctOption] = answerCounts[q.correctOption]! + 1;
      }
      expect(answerCounts.values.every((n) => n == 6 || n == 7), isTrue);
      if (!csat) {
        expect(
            exam.questions
                .where((q) => q.skill == MockExamSkill.vocabulary)
                .length,
            8);
        expect(
            exam.questions
                .where((q) => q.skill == MockExamSkill.grammar)
                .length,
            9);
        expect(
            exam.questions
                .where((q) => q.skill == MockExamSkill.reading)
                .length,
            8);
      }
    }
  });

  test('legacy pack is not loaded as a mock exam; old file stays intact',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('exam-pack-v1-test');
    addTearDown(() => directory.delete(recursive: true));
    final legacy = File('${directory.path}/mock-exams-v1.json');
    final legacyBytes = gzip.decode(
        await File('supabase/learning/mock-exams-v1.json.gz').readAsBytes());
    await legacy.writeAsBytes(legacyBytes);
    final pack = MockExamPack(
        file: () async => File('${directory.path}/${MockExamPack.filename}'));
    expect(await pack.load(), isEmpty);
    expect(await legacy.exists(), isTrue);
    expect(() => MockExamPack.decode(utf8.decode(legacyBytes)),
        throwsA(DictionaryFailure.invalidPack));
  });

  test('rejects bad versions, incorrect CSAT options and legacy ids', () async {
    expect(() => MockExamPack.decode('{"version":1,"exams":[]}'),
        throwsA(DictionaryFailure.invalidPack));
    expect(
        () => MockExamPack.decode(
            '{"version":2,"kind":"curated-original","exams":[]}'),
        throwsA(DictionaryFailure.invalidPack));
    final raw = jsonDecode(utf8.decode(await _releaseBytes())) as Map;
    final csat =
        (raw['exams'] as List).firstWhere((e) => e['level'] == 'CSAT_JAPANESE');
    (csat['questions'][0]['options'] as List).removeLast();
    expect(() => MockExamPack.decode(jsonEncode(raw)),
        throwsA(DictionaryFailure.invalidPack));
    final fresh = jsonDecode(utf8.decode(await _releaseBytes())) as Map;
    fresh['exams'][0]['round'] = 3;
    expect(() => MockExamPack.decode(jsonEncode(fresh)),
        throwsA(DictionaryFailure.invalidPack));
  });
}
