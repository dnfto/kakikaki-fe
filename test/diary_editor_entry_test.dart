import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/domain/entity/user.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/diary/domain/model/diary_feedback_result.dart';
import 'package:kakikaki/features/diary/domain/model/diary_list_item.dart';
import 'package:kakikaki/features/diary/domain/model/diary_recommendation_item.dart';
import 'package:kakikaki/features/diary/domain/repository/bookmark_repository.dart';
import 'package:kakikaki/features/diary/domain/repository/diary_repository.dart';
import 'package:kakikaki/features/diary/domain/usecase/get_diary_feedback_usecase.dart';
import 'package:kakikaki/features/diary/presentation/bloc/feedback/diary_feedback_bloc.dart';
import 'package:kakikaki/features/diary/presentation/bloc/list/diary_list_bloc.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_feedback_page.dart';
import 'package:kakikaki/features/diary/presentation/page/diary_list_page.dart';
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
    getIt.registerSingleton<GlobalBloc>(_GlobalMember());
    getIt.registerFactory<DiaryFeedbackBloc>(
        () => DiaryFeedbackBloc(_Bookmarks(), _Diaries()));
    addTearDown(() async {
      await getIt.unregister<DiaryFeedbackBloc>();
      await getIt.unregister<GlobalBloc>();
    });
    await _showPage(tester, DiaryFeedbackPage(result: feedback));

    await tester.tap(find.byIcon(Icons.edit));
    await tester.pumpAndSettle();

    expect(find.text('editor:diary-1:$original'), findsOneWidget);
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

  @override
  String get currentUserId => 'member-1';

  @override
  Future<List<DiaryListItem>> getDiaries({required String userId}) async =>
      [if (diary case final value?) value];

  @override
  Stream<DiaryListItem?> watchUpdates({String? diaryId}) =>
      const Stream.empty();
}

class _Feedback extends Fake implements GetDiaryFeedbackUseCase {}
