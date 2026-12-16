import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/domain/entity/user.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/data/source/diary_draft_store.dart';
import 'package:kakikaki/features/diary/domain/model/diary_draft.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/core/domain/model/part_of_speech.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/shared_diary.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/repository/bookmark_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/diary/presentation/page/shared_diary_page.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_feedback_page.dart';
import 'package:kakikaki/features/diary/presentation/bloc/feedback/diary_feedback_bloc.dart';
import 'package:kakikaki/features/diary/presentation/widgets/shared_diary_card.dart';
import 'package:kakikaki/features/home/presentation/bloc/home_bloc.dart';
import 'package:kakikaki/features/home/presentation/page/home_page.dart';
import 'package:kakikaki/features/points/data/points_repository.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:kakikaki/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home shows five shared diaries above the full feed link',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final repository = _DiaryRepository();
    final homeBloc = HomeBloc(repository, _FeedbackUseCase());
    getIt.registerSingleton<HomeBloc>(homeBloc);
    getIt.registerSingleton<GlobalBloc>(
        _GlobalBloc(user: const User(id: "signed-in-user")));
    getIt.registerSingleton<DiaryRepository>(repository);
    final bookmarks = _Bookmarks();
    getIt.registerFactory<DiaryFeedbackBloc>(
        () => DiaryFeedbackBloc(bookmarks, repository));
    addTearDown(() async {
      await getIt.unregister<DiaryFeedbackBloc>();
      await getIt.unregister<DiaryRepository>();
      await getIt.unregister<GlobalBloc>();
      await getIt.unregister<HomeBloc>();
      await homeBloc.close();
    });
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(path: '/home', builder: (_, __) => const HomePage()),
      GoRoute(
        path: '/diary/shared',
        builder: (_, __) => const SharedDiaryPage(),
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

    expect(repository.limits, [6]);
    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isFalse);
    expect(find.byType(SharedDiaryCard), findsNWidgets(5));
    expect(find.text('2026년 12월 6일'), findsOneWidget);
    expect(find.text('작성자 6'), findsNothing);
    expect(find.text('다른 사람의 일기 엿보기'), findsNothing);
    final entries = tester
        .widgetList<SharedDiaryCard>(find.byType(SharedDiaryCard))
        .map((card) => card.entry.id);
    expect(entries, ['6', '5', '4', '3', '2']);
    final more = find.text('더보기');
    expect(
        tester.getTopLeft(more).dy,
        greaterThan(
            tester.getBottomLeft(find.byType(SharedDiaryCard).last).dy));

    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();

    expect(find.byType(SharedDiaryPage), findsOneWidget);
    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isTrue);
    expect(repository.limits, [6, null]);
    await tester.tap(find.byType(SharedDiaryCard).first);
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<DiaryFeedbackPage>(find.byType(DiaryFeedbackPage))
            .readOnly,
        isTrue);
    final reading = find.text('にっき');
    expect(
        tester.widget<Text>(reading).style?.color, isNot(Colors.transparent));
    await tester.tap(find.text('후리가나'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(reading).style?.color, Colors.transparent);
    await tester.tap(find.text('후리가나'));
    await tester.pumpAndSettle();
    expect(
        tester.widget<Text>(reading).style?.color, isNot(Colors.transparent));
    expect(find.text('※ 이 피드백은 오프라인 AI를 통해 생성되었습니다.'), findsOneWidget);
    expect(find.text('문법·표현 피드백'), findsOneWidget);
    expect(find.text('문법·표현 피드백 0개'), findsNothing);
    expect(find.byIcon(Icons.edit), findsNothing);
    expect(find.byIcon(Icons.delete), findsNothing);
    await tester.tap(find.text('추천표현'));
    await tester.pumpAndSettle();
    expect(find.text('공유 추천 표현'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    await tester.tap(find.byIcon(Icons.bookmark_border));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(bookmarks.saved, isTrue);
    expect(bookmarks.lastUser, 'signed-in-user');
    expect(bookmarks.lastShared, isTrue);
    await tester.tap(find.byIcon(Icons.bookmark));
    await tester.pumpAndSettle();
    expect(bookmarks.saved, isFalse);
    expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
    expect(find.text('두 번째 예문'), findsNothing);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await tester.pumpAndSettle();
    expect(find.text('두 번째 예문'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    repository.available = 5;
    router.pop();
    await tester.pumpAndSettle();
    expect(find.byType(SharedDiaryCard), findsNWidgets(5));
    expect(find.text('더보기'), findsNothing);
  });

  testWidgets('home shows only the selected diary and this account’s drafts',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final selected = DateUtils.dateOnly(DateTime.now());
    final previous = selected.subtract(const Duration(days: 1));
    final repository = _DiaryRepository()
      ..selectedDiary = DiaryListItem(
        id: 'submitted',
        content: '선택한 날짜에 제출한 일기',
        createdAt: selected,
        feedbackStatus: 'completed',
      );
    const account = 'signed-in-user';
    final store = DiaryDraftStore.instance;
    final own = DiaryDraft(
      id: DiaryDraftStore.idFor(previous, null),
      date: previous,
      content: '내 임시저장 일기',
      savedAt: DateTime.now(),
    );
    await store.save(account, own);
    await store.save(
      'other-user',
      DiaryDraft(
        id: own.id,
        date: own.date,
        content: '다른 계정 임시저장 일기',
        savedAt: own.savedAt,
      ),
    );
    final homeBloc = HomeBloc(repository, _FeedbackUseCase());
    getIt.registerSingleton<HomeBloc>(homeBloc);
    getIt.registerSingleton<GlobalBloc>(
        _GlobalBloc(user: const User(id: account)));
    final points = _HomePointsRepository();
    addTearDown(points.wallet.close);
    addTearDown(() async {
      await getIt.unregister<GlobalBloc>();
      await getIt.unregister<HomeBloc>();
      await homeBloc.close();
    });
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(
          path: '/home',
          builder: (_, __) => HomePage(pointsRepository: points)),
      GoRoute(
        path: '/diary/write',
        builder: (_, state) => Scaffold(
          body: Text('draft:${state.uri.queryParameters['draft-id']}'),
        ),
      ),
      GoRoute(
        path: '/my/diaries',
        builder: (_, __) => const Scaffold(body: Text('Diary list route')),
      ),
      GoRoute(
        path: '/my/points',
        builder: (_, __) =>
            const Scaffold(body: Text('Point management route')),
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

    final submitted = find.text('선택한 날짜에 제출한 일기');
    final draft = find.text(own.content);
    expect(submitted, findsOneWidget);
    expect(draft, findsOneWidget);
    expect(tester.getTopLeft(draft).dy,
        greaterThan(tester.getTopLeft(submitted).dy));
    expect(tester.getTopLeft(draft).dy,
        lessThan(tester.getTopLeft(find.text('최근 공유 일기')).dy));
    expect(find.text('다른 계정 임시저장 일기'), findsNothing);
    expect(find.textContaining('미작성'), findsNothing);
    expect(repository.latestReads, 0);

    points.wallet.add(0);
    await tester.pumpAndSettle();
    expect(find.text('🪙 0'), findsOneWidget);
    points.balance.complete(const PointBalance(
      balance: 25,
      onlineFeedbackCost: 0,
      isUnlimited: true,
    ));
    await tester.pumpAndSettle();
    final pointBalance = find.text('🪙 ∞');
    expect(pointBalance, findsOneWidget);
    final appBar = tester.widget<AppBar>(find.byType(AppBar));
    expect(appBar.centerTitle, isFalse);
    await tester.tap(pointBalance);
    await tester.pumpAndSettle();
    expect(find.text('Point management route'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    final resume = find.byTooltip('계속 작성');
    expect(
        find.descendant(of: resume, matching: find.byIcon(Icons.edit_outlined)),
        findsOneWidget);
    expect(find.text('계속 작성'), findsNothing);
    await tester.ensureVisible(resume);
    await tester.tap(resume);
    await tester.pumpAndSettle();
    expect(find.text('draft:${own.id}'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    final diaryList = find.text('내가 쓴 일기 모아보기');
    await tester.ensureVisible(diaryList);
    await tester.tap(diaryList);
    await tester.pumpAndSettle();
    expect(find.text('Diary list route'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();

    final deleteDraft = find.byTooltip('임시저장 삭제');
    await tester.ensureVisible(deleteDraft);
    await tester.tap(deleteDraft);
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    expect(draft, findsNothing);
    expect(await store.load(account), isEmpty);
    expect(await store.load('other-user'), hasLength(1));

    homeBloc.add(HomeEvent.dateChanged(previous));
    homeBloc.add(HomeEvent.loadDiaryForDate(previous, false));
    await tester.pumpAndSettle();
    expect(submitted, findsNothing);
    expect(repository.latestReads, 0);
  });

  testWidgets(
      'opening a diary in progress navigates once to its waiting screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    const diaryId = 'processing-diary';
    final repository = _DiaryRepository()
      ..selectedDiary = DiaryListItem(
        id: diaryId,
        content: '오늘 작성한 일기',
        createdAt: DateUtils.dateOnly(DateTime.now()),
        feedbackStatus: 'processing',
      );
    final pending = Completer<FeedbackProcessResponse>();
    final feedback = _PendingFeedbackUseCase(pending.future);
    final homeBloc = HomeBloc(repository, feedback);
    getIt.registerSingleton<HomeBloc>(homeBloc);
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc());
    addTearDown(() async {
      await getIt.unregister<GlobalBloc>();
      await getIt.unregister<HomeBloc>();
      await homeBloc.close();
    });
    String? openedDiaryId;
    Object? routeExtra;
    final router = GoRouter(initialLocation: '/home', routes: [
      GoRoute(path: '/home', builder: (_, __) => const HomePage()),
      GoRoute(
        path: '/diary/processing',
        builder: (_, state) {
          openedDiaryId = state.uri.queryParameters['diary-id'];
          routeExtra = state.extra;
          return const Scaffold(body: Text('Feedback waiting screen'));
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
    await tester.pump();
    final card = find.text('오늘 작성한 일기');
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.tap(card);
    await tester.pump();
    expect(feedback.requests, [diaryId]);

    pending.complete(
        FeedbackProcessResponse(status: FeedbackProcessStatus.processing));
    await tester.pumpAndSettle();
    expect(find.text('Feedback waiting screen'), findsOneWidget);
    expect(openedDiaryId, diaryId);
    expect(routeExtra, isNull);
    expect(homeBloc.state.processingDiaryId, isNull);

    repository.selectedDiary = repository.selectedDiary!.copyWith(
      feedbackStatus: 'completed',
      correctedContent: '교정된 일기',
    );
    router.pop();
    await tester.pumpAndSettle();
    expect(homeBloc.state.selectedDateDiary?.feedbackStatus, 'completed');
    expect(find.text('Feedback waiting screen'), findsNothing);
  });
}

class _GlobalBloc extends Fake implements GlobalBloc {
  _GlobalBloc({User? user}) : state = GlobalState(isLoggedIn: true, user: user);

  @override
  final GlobalState state;

  @override
  Stream<GlobalState> get stream => const Stream.empty();
}

class _FeedbackUseCase extends Fake implements GetDiaryFeedbackUseCase {}

class _HomePointsRepository extends PointsRepository {
  final balance = Completer<PointBalance>();
  final wallet = StreamController<int>.broadcast(sync: true);

  @override
  Future<PointBalance> getBalance({String? expectedUserId}) => balance.future;

  @override
  Stream<int> watchBalance(String userId) => wallet.stream;
}

class _PendingFeedbackUseCase extends Fake implements GetDiaryFeedbackUseCase {
  _PendingFeedbackUseCase(this.response);

  final Future<FeedbackProcessResponse> response;
  final requests = <String>[];

  @override
  Future<FeedbackProcessResponse> call(String diaryId) {
    requests.add(diaryId);
    return response;
  }
}

class _Bookmarks extends Fake implements BookmarkRepository {
  bool saved = false;
  String? lastUser;
  bool? lastShared;
  @override
  Future<Set<int>> fetchBookmarkedIndices({
    required String userId,
    required String diaryId,
    required List<DiaryRecommendationItem> recommendations,
  }) async =>
      saved ? {0} : {};
  @override
  Future<void> toggleBookmark({
    required DiaryRecommendationItem item,
    required String userId,
    required String diaryId,
    required bool currentStatus,
    bool shared = false,
  }) async {
    lastUser = userId;
    lastShared = shared;
    saved = !currentStatus;
  }
}

class _DiaryRepository extends Fake implements DiaryRepository {
  final limits = <int?>[];
  int available = 6;
  int latestReads = 0;
  DiaryListItem? selectedDiary;

  @override
  Future<DiaryFeedbackResult?> getSharedDiaryFeedback(String diaryId) async =>
      DiaryFeedbackResult(
        diaryId: diaryId,
        date: DateTime.utc(2026, 12, 1),
        originalText: '공개 원문',
        correctedText: '日記を書きました。\n明日も書きます。',
        correctedContentFurigana: ' [日記](にっき)を書きました。\r\n明日も書きます。 ',
        generatedOffline: true,
        spellingFeedback: [],
        recommendations: const [
          DiaryRecommendationItem(
              word: '日記',
              reading: 'にっき',
              pos: PartOfSpeech.noun,
              meaningTranslated: '공유 추천 표현',
              connection: '',
              exampleJp: '最初の例文。',
              exampleTranslated: '첫 예문',
              exampleEn: '',
              level: JLPTLevel.n5,
              examples: [
                {'jp': '最初の例文。', 'ko': '첫 예문'},
                {'jp': '二つ目の例文。', 'ko': '두 번째 예문'}
              ])
        ],
      );

  @override
  String get currentUserId => 'signed-in-user';

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      const Stream.empty();

  @override
  Future<Set<DateTime>> getWrittenDates({required String userId}) async => {};

  @override
  Future<DiaryListItem?> getLatestDiary({required String userId}) async {
    latestReads++;
    return selectedDiary;
  }

  @override
  Future<DiaryListItem?> getDiaryByDate({
    required String userId,
    required DateTime date,
  }) async {
    final diary = selectedDiary;
    return DateUtils.isSameDay(diary?.createdAt, date) ? diary : null;
  }

  @override
  Future<List<SharedDiary>> getSharedDiaries({
    SharedDiary? before,
    int? limit,
  }) async {
    limits.add(limit);
    final diaries = [
      for (var n = available; n >= 1; n--)
        SharedDiary(
          id: '$n',
          date: DateTime.utc(2026, 12, n),
          content: '공유한 일기 $n',
          nickname: '작성자 $n',
        ),
    ];
    return limit == null ? diaries : diaries.take(limit).toList();
  }
}
