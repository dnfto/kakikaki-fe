import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/core/utils/kanji_db_helper.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a damaged local KanjiVG database is restored from the bundle',
      () async {
    final directory = await Directory.systemTemp.createTemp('kanjivg-test-');
    addTearDown(() => directory.delete(recursive: true));
    final installed = File('${directory.path}/kanji-strokes-v1.db');
    await installed.create();
    const channel = MethodChannel('com.tekartik.sqflite');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    databaseFactory = databaseFactorySqflitePlugin;
    addTearDown(() => databaseFactory = null);
    const svg =
        '<svg><path id="kvg:065e5-s1" d="M10,10c1,2,3,4,5,6s7,8,9,10"/></svg>';

    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getDatabasesPath':
          return directory.path;
        case 'openDatabase':
          if (await installed.length() == 0) {
            throw PlatformException(
                code: 'sqlite_error', message: 'bad database');
          }
          final header = await installed.openRead(0, 16).single;
          expect(utf8.decode(header), 'SQLite format 3\u0000');
          expect(call.arguments['readOnly'], isTrue);
          return {'id': 1};
        case 'query':
          final sql = (call.arguments['sql'] as String).toLowerCase();
          if (sql == 'pragma user_version') {
            return [
              {'user_version': 1}
            ];
          }
          expect(sql, contains('kanji_data'));
          final arguments = call.arguments['arguments'];
          if (arguments != null) expect(arguments, ['日']);
          return [
            {'svg_data': Uint8List.fromList(gzip.encode(utf8.encode(svg)))}
          ];
        case 'closeDatabase':
          return null;
        default:
          throw MissingPluginException(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await KanjiDbHelper.getSvgData('日'), svg);
    await (await KanjiDbHelper.database).close();
  });

  testWidgets('kanji taps select the exact annotated character',
      (tester) async {
    String? selected;
    await tester.pumpWidget(MaterialApp(
      home: Material(
        child: RubyText(
          text: '[食べ物](たべもの) [𠮷](よし)',
          baseStyle: const TextStyle(fontSize: 20),
          usePopup: false,
          onKanjiTap: (text) => selected = text,
        ),
      ),
    ));

    expect(find.text('べ'), findsOneWidget);
    await tester.tap(find.text('物'));
    expect(selected, '物');
    await tester.tap(find.text('𠮷'));
    expect(selected, '𠮷');
  });
}
