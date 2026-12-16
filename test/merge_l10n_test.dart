import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/merge_l10n.dart';

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('kaki-locales-');
    for (final code in ['en', 'ko', 'ja']) {
      Directory('${root.path}/$code').createSync();
      File('${root.path}/$code/common.arb').writeAsStringSync(
        jsonEncode({'@@locale': code, 'title': code}),
      );
    }
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('a fresh checkout creates the bundles without rewriting sources', () {
    final original = File('${root.path}/ko/common.arb');
    final before = original.readAsStringSync();
    File('${root.path}/ko/diary.arb')
        .writeAsStringSync('{"@@locale":"ko","diary":"일기"}');
    mergeLocales(root);
    expect(original.readAsStringSync(), before);
    expect(jsonDecode(File('${root.path}/ko.arb').readAsStringSync()),
        {'@@locale': 'ko', 'title': 'ko', 'diary': '일기'});
    expect(File('${root.path}/en.arb').existsSync(), isTrue);
    expect(File('${root.path}/ja.arb').existsSync(), isTrue);
  });

  test('a duplicate key or wrong locale fails generation', () {
    final feature = File('${root.path}/en/diary.arb');
    feature.writeAsStringSync('{"@@locale":"en","title":"duplicate"}');
    expect(() => mergeLocales(root), throwsFormatException);
    feature.writeAsStringSync('{"@@locale":"ja","diary":"日記"}');
    expect(() => mergeLocales(root), throwsFormatException);
  });
}
