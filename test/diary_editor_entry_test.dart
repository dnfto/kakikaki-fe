import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/domain/entity/user.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/model/spelling_feedback_item.dart';
import 'package:kakikaki/features/diary/domain/repository/bookmark_repository.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/diary/presentation/bloc/feedback/diary_feedback_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/list/diary_list_bloc.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_feedback_page.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_list_page.dart';
import 'package:kakikaki/features/diary/presentation/widgets/ruby_text_with_highlights.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  testWidgets('feedback edit opens when quota cannot be checked',
      (tester) async {
    const original = '今日は日本語の日記を書きました。';
    final feedback = DiaryFeedbackResult(
      diaryId: 'diary-1',
      date: DateTime.utc(2026, 1, 1),
      originalText: original,
      correctedText: original,
      spellingFeedback: const [],
      recommendations: const [],
    );
    _registerFeedback(_Diaries());
    await _showPage(tester, DiaryFeedbackPage(result: feedback));

    _expectToggleRow(tester, ['후리가나', '일기 공개']);
    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();

    expect(find.text('editor:diary-1:$original'), findsOneWidget);
  });

  testWidgets('feedback toggles share a row and save without reprocessing',
      (tester) async {
    _setNarrowViewport(tester);
    final diaries = _Diaries();
    _registerFeedback(diaries);
    const annotated = '[今日](きょう)は日本語で日記を書きました。';
    final feedback = DiaryFeedbackResult(
      diaryId: 'diary-1',
      date: DateTime.utc(2026, 1, 1),
      originalText: '今日は日本語の日記を書きました。',
      correctedText: '今日は日本語で日記を書きました。',
      correctedContentFurigana: annotated,
      spellingFeedback: const [],
      recommendations: const [],
    );
    await _showPage(tester, DiaryFeedbackPage(result: feedback));

    final switches = _expectToggleRow(tester, [
      '후리가나',
      '교정된 일기',
      '일기 공개',
    ]);
    expect(
      find.text('공유하면 다른 로그인 회원이 이 일기의 피드백을 볼 수 있어요.'),
      findsNothing,
    );
    final toggle = switches.last;
    final corrected = _findCorrection(annotated);
    expect(tester.getBottomLeft(toggle).dy,
        lessThan(tester.getTopLeft(corrected).dy));
    expect(tester.widget<Switch>(toggle).value, isFalse);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(diaries.sharingWrites, [true]);
    expect(corrected, findsOneWidget);

    diaries.rejectNextSharingWrite = true;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('공유 설정 변경을 확인하지 못했어요'), findsOneWidget);
    await tester.tap(find.text('확인'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(diaries.sharingWrites, [true, false, false]);
    expect(find.byIcon(Icons.edit), findsOneWidget);

    diaries.loseNextSharingResponse = true;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(find.textContaining('공유 설정 변경을 확인하지 못했어요'), findsNothing);
  });

  testWidgets('furigana can be hidden and shown in either diary version',
      (tester) async {
    _registerFeedback(_Diaries());
    final feedback = DiaryFeedbackResult(
      diaryId: 'diary-1',
      date: DateTime.utc(2026, 1, 1),
      originalText: '明日は日記を書きました。',
      contentFurigana: '[明日](あした)は日記を書きました。',
      correctedText: '今日は日記を書きました。',
      correctedContentFurigana: '[今日](きょう)は日記を書きました。',
      spellingFeedback: const [],
      recommendations: const [],
    );
    await _showPage(tester, DiaryFeedbackPage(result: feedback));
    final switches = _expectToggleRow(tester, [
      '후리가나',
      '교정된 일기',
      '일기 공개',
    ]);
    final furigana = switches[0];
    final correctedDiary = switches[1];

    expect(_findVisibleReading('きょう'), findsOneWidget);
    await tester.tap(furigana);
    await tester.pumpAndSettle();
    expect(_findVisibleReading('きょう'), findsNothing);

    await tester.tap(correctedDiary);
    await tester.pumpAndSettle();
    expect(_findVisibleReading('あした'), findsNothing);
    await tester.tap(furigana);
    await tester.pumpAndSettle();
    expect(_findVisibleReading('あした'), findsOneWidget);
  });

  testWidgets(
      'offline feedback keeps furigana and centers its notice above the diary',
      (tester) async {
    _setNarrowViewport(tester);
    _registerFeedback(_Diaries());
    final feedback = DiaryFeedbackResult(
      diaryId: 'diary-1',
      date: DateTime.utc(2026, 1, 1),
      originalText: '日記を書きました。',
      correctedText: '日本語で日記を書きました。',
      generatedOffline: true,
      spellingFeedback: const [],
      recommendations: const [],
    );
    await _showPage(tester, DiaryFeedbackPage(result: feedback));
    final switches = _expectToggleRow(tester, [
      '후리가나',
      '교정된 일기',
      '일기 공개',
    ]);
    final disclosure = find.textContaining('오프라인 AI를 통해 생성');
    final diary = _findCorrection(feedback.correctedText);
    expect(
      tester.getTopLeft(disclosure).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(switches.last).dy),
    );
    final diaryTop = tester.getRect(diary).topCenter;
    final disclosureBottom = tester.getRect(disclosure).bottomCenter;
    expect(tester.widget<Text>(disclosure).textAlign, TextAlign.center);
    expect(diaryTop.dx, closeTo(tester.view.physicalSize.width / 2, 1));
    expect(disclosureBottom.dx, closeTo(diaryTop.dx, 1));
    expect(diaryTop.dy - disclosureBottom.dy, inInclusiveRange(0, 26));
  });

  testWidgets('legacy feedback highlights only edited diary characters',
      (tester) async {
    const original = '図書館で猫と猫を見た。最後に犬だけを見た。';
    const corrected = '図書室で犬と猫を見た。最後に犬を見た。';
    const annotated = '[図書室](としょしつ)で犬と猫を見た。最後に犬を見た。';
    final feedback = DiaryFeedbackResult(
      diaryId: 'diary-1',
      date: DateTime.utc(2026, 1, 1),
      originalText: original,
      correctedText: corrected,
      correctedContentFurigana: annotated,
      generatedOffline: true,
      spellingFeedback: const [
        SpellingFeedbackItem(
          original: original,
          corrected: corrected,
          reason: '표현을 교정했어요.',
        ),
      ],
      recommendations: const [],
    );
    _registerFeedback(_Diaries());
    await _showPage(tester, DiaryFeedbackPage(result: feedback));

    final body = _findCorrection(annotated);
    final note = _findCorrection(corrected);
    final errorColor = Theme.of(tester.element(body)).colorScheme.error;
    for (final paragraph in [body, note]) {
      final spans = _renderedTextSpans(tester, paragraph);
      final highlighted =
          spans.where((span) => span.style?.color == errorColor);
      expect(highlighted.map((span) => span.text), unorderedEquals(['室', '犬']));
      expect(highlighted.map((span) => span.style?.fontWeight),
          everyElement(FontWeight.bold));
      expect(spans.where((span) => span.style?.fontWeight == FontWeight.bold),
          unorderedEquals(highlighted));
    }

    final normalBody = _renderedTextSpans(tester, body)
        .where((span) => span.style?.color != errorColor);
    expect(normalBody.map((span) => span.style?.fontWeight),
        everyElement(FontWeight.w400));
    expect(normalBody.map((span) => span.text), contains('犬'));
    expect(normalBody.map((span) => span.text).join(), contains('図書'));
  });

  testWidgets('feedback viewed by another member has no sharing switch',
      (tester) async {
    _setNarrowViewport(tester);
    final diaries = _Diaries();
    _registerFeedback(diaries);
    final feedback = DiaryFeedbackResult(
      diaryId: 'diary-1',
      date: DateTime.utc(2026, 1, 1),
      originalText: '日記を書きました。',
      correctedText: '日本語で日記を書きました。',
      correctedContentFurigana: '[日本語](にほんご)で日記を書きました。',
      spellingFeedback: const [],
      recommendations: const [],
    );
    await _showPage(
        tester, DiaryFeedbackPage(result: feedback, readOnly: true));
    _expectToggleRow(tester, ['후리가나', '교정된 일기']);
    expect(find.text('일기 공개'), findsNothing);
    expect(find.text('공개'), findsNothing);
    expect(diaries.sharingReads, 0);
  });

  testWidgets('long failed diary opens the editor instead of retrying online',
      (tester) async {
    final content = List.filled(101, '日').join();
    final diary = DiaryListItem(
      id: 'diary-2',
      createdAt: DateTime.utc(2026, 1, 1),
      content: content,
      feedbackStatus: 'failed',
    );
    getIt.registerSingleton<GlobalBloc>(_GlobalMember());
    getIt.registerFactory<DiaryListBloc>(
        () => DiaryListBloc(_Feedback(), _Diaries(diary)));
    addTearDown(() async {
      await getIt.unregister<DiaryListBloc>();
      await getIt.unregister<GlobalBloc>();
    });
    await _showPage(tester, const DiaryListPage());

    await tester.tap(find.text('분석 실패'));
    await tester.pumpAndSettle();

    expect(find.text('editor:diary-2:$content'), findsOneWidget);
  });
}

void _setNarrowViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 700);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

List<Finder> _expectToggleRow(WidgetTester tester, List<String> labels) {
  final appBar = find.byType(AppBar);
  expect(tester.widget<AppBar>(appBar).centerTitle, isFalse);
  final switches = find.byType(Switch);
  expect(switches, findsNWidgets(labels.length));
  expect(find.byType(SwitchListTile), findsNothing);
  final row = List.generate(labels.length, switches.at);
  final firstCenter = tester.getCenter(row.first);
  var bounds = tester.getRect(row.first);
  for (var index = 0; index < labels.length; index++) {
    final label = find.text(labels[index]);
    final labelCenter = tester.getCenter(label);
    final switchCenter = tester.getCenter(row[index]);
    bounds = bounds.expandToInclude(tester.getRect(label));
    bounds = bounds.expandToInclude(tester.getRect(row[index]));
    expect(switchCenter.dx, closeTo(labelCenter.dx, 1));
    expect(switchCenter.dy, closeTo(firstCenter.dy, 1));
    if (index > 0) {
      expect(switchCenter.dx, greaterThan(tester.getCenter(row[index - 1]).dx));
    }
  }
  expect(bounds.center.dx, closeTo(tester.getCenter(appBar).dx, 1));
  return row;
}

Finder _findCorrection(String text) => find.byWidgetPredicate(
    (widget) => widget is RubyTextWithHighlights && widget.text == text);

Finder _findVisibleReading(String reading) => find.byWidgetPredicate(
      (widget) =>
          widget is Text &&
          widget.data == reading &&
          widget.style?.color != Colors.transparent,
    );

Iterable<TextSpan> _renderedTextSpans(WidgetTester tester, Finder paragraph) {
  final spans = <TextSpan>[];
  final text = find.descendant(of: paragraph, matching: find.byType(RichText));
  for (final richText in tester.widgetList<RichText>(text)) {
    richText.text.visitChildren((span) {
      if (span is TextSpan) spans.add(span);
      return true;
    });
  }
  return spans;
}

void _registerFeedback(_Diaries diaries) {
  getIt.registerSingleton<GlobalBloc>(_GlobalMember());
  getIt.registerSingleton<DiaryRepository>(diaries);
  getIt.registerFactory<DiaryFeedbackBloc>(
    () => DiaryFeedbackBloc(_Bookmarks(), diaries),
  );
  addTearDown(() async {
    await getIt.unregister<DiaryFeedbackBloc>();
    await getIt.unregister<DiaryRepository>();
    await getIt.unregister<GlobalBloc>();
  });
}

Future<void> _showPage(WidgetTester tester, Widget page) async {
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, __) => page),
    GoRoute(
      path: '/diary/write',
      builder: (_, state) {
        final params = state.uri.queryParameters;
        return Scaffold(
          body:
              Text('editor:${params['diary-id']}:${params['initial-content']}'),
        );
      },
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(
    routerConfig: router,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ko'),
  ));
  await tester.pumpAndSettle();
}

class _GlobalMember extends Fake implements GlobalBloc {
  @override
  GlobalState get state => const GlobalState(
        isLoggedIn: true,
        user: User(id: 'member-1'),
      );
}

class _Bookmarks extends Fake implements BookmarkRepository {
  @override
  Future<Set<int>> fetchBookmarkedIndices({
    required String userId,
    required String diaryId,
    required List<DiaryRecommendationItem> recommendations,
  }) async =>
      {};
}

class _Diaries extends Fake implements DiaryRepository {
  _Diaries([this.diary]);
  final DiaryListItem? diary;
  final sharingWrites = <bool>[];
  var sharingReads = 0;
  var rejectNextSharingWrite = false;
  var loseNextSharingResponse = false;
  var _shared = false;

  @override
  String get currentUserId => 'member-1';

  @override
  Future<List<DiaryListItem>> getDiaries({required String userId}) async =>
      [if (diary case final value?) value];

  @override
  Future<bool> getDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
  }) async {
    sharingReads++;
    return _shared;
  }

  @override
  Future<bool> setDiaryFeedbackSharing({
    required String diaryId,
    required String userId,
    required bool shared,
  }) async {
    expect(diaryId, 'diary-1');
    expect(userId, currentUserId);
    sharingWrites.add(shared);
    if (rejectNextSharingWrite) {
      rejectNextSharingWrite = false;
      throw Exception('connection lost');
    }
    _shared = shared;
    if (loseNextSharingResponse) {
      loseNextSharingResponse = false;
      throw Exception('response lost after saving');
    }
    return _shared;
  }

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      const Stream.empty();
}

class _Feedback extends Fake implements GetDiaryFeedbackUseCase {}
