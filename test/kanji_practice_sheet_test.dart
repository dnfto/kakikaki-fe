import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/widget/text/ruby_text.dart';
import 'package:kakikaki/core/utils/kanji_db_helper.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets('kanji taps open a bottom sheet and strokes play once',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final supabase = (await tester.runAsync(() => Supabase.initialize(
      url: 'https://example.test',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: false,
        detectSessionInUri: false,
        localStorage: EmptyLocalStorage(),
      ),
      debug: false,
    )))!;
    addTearDown(supabase.dispose);
    final directory = Directory.systemTemp.createTempSync('kanji-sheet-test-');
    File('${directory.path}/kanji-strokes-v1.db').createSync();
    const channel = MethodChannel('com.tekartik.sqflite');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    databaseFactory = databaseFactorySqflitePlugin;
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      databaseFactory = null;
      directory.deleteSync(recursive: true);
    });
    const svg = '<svg><path id="kvg:065e5-s1" d="M10,10L30,60"/></svg>';
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'getDatabasesPath':
          return directory.path;
        case 'openDatabase':
          return {'id': 1};
        case 'query':
          final sql = (call.arguments['sql'] as String).toLowerCase();
          return sql == 'pragma user_version'
              ? [
                  {'user_version': 1}
                ]
              : [
                  {
                    'svg_data':
                        Uint8List.fromList(gzip.encode(utf8.encode(svg)))
                  }
                ];
        case 'closeDatabase':
          return null;
        default:
          throw MissingPluginException(call.method);
      }
    });

    await tester.runAsync(() => KanjiDbHelper.getSvgData('日'));
    await tester.pumpWidget(const MaterialApp(
      locale: Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: RubyText(text: '[日](ひ)', baseStyle: TextStyle(fontSize: 20)),
      ),
    ));
    await tester.tap(find.text('日'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    final sheet = find.byType(BottomSheet);
    final screenHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(sheet, findsOneWidget);
    expect(find.text('Kanji writing practice'), findsNothing);
    expect(find.byIcon(Icons.close), findsNothing);
    expect(tester.getSize(sheet).height / screenHeight, closeTo(0.8, 0.05));
    expect(find.text('Words containing 日'), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(find.byIcon(Icons.repeat), findsNothing);

    await tester.tap(find.byIcon(Icons.play_arrow));
    await tester.pump();
    expect(find.byIcon(Icons.pause), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tapAt(const Offset(10, 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(sheet, findsNothing);
    await tester.runAsync(() async => (await KanjiDbHelper.database).close());
  });
}
