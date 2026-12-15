import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/base/bloc/common/common_cubit.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:kakikaki/features/vocabulary/presentation/bloc/detail/vocabulary_detail_bloc.dart';
import 'package:kakikaki/features/vocabulary/presentation/bloc/list/vocabulary_list_bloc.dart';
import 'package:kakikaki/features/vocabulary/presentation/page/vocabulary_detail_page.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  testWidgets('diary action stays at the bottom while examples scroll',
      (tester) async {
    final detail = _DetailBloc();
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc());
    getIt.registerSingleton<VocabularyListBloc>(_ListBloc());
    getIt.registerSingleton<VocabularyDetailBloc>(detail);
    addTearDown(() async {
      await getIt.unregister<VocabularyDetailBloc>();
      await getIt.unregister<VocabularyListBloc>();
      await getIt.unregister<GlobalBloc>();
      await detail.commonCubit.close();
    });
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, __) =>
            const VocabularyDetailPage(id: 1, type: VocabularyType.word),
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
    final button = find.text('그날의 일기 보기');
    final position = tester.getCenter(button);
    expect(find.byType(ExpansionTile), findsNothing);
    final scroll = find.byType(SingleChildScrollView);
    expect(scroll, findsOneWidget);
    await tester.drag(scroll, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.getCenter(button), position);
    expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels,
        greaterThan(0));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(detail.events.last,
        const VocabularyDetailEvent.diaryFeedbackRequested());
  });
}

class _GlobalBloc extends Fake implements GlobalBloc {}

class _ListBloc extends Fake implements VocabularyListBloc {
  @override
  final state = const VocabularyListState();
}

class _DetailBloc extends Fake implements VocabularyDetailBloc {
  @override
  final commonCubit = CommonCubit();
  @override
  bool get autoClose => false;
  @override
  Stream<VocabularyDetailState> get stream => const Stream.empty();
  @override
  final state = VocabularyDetailState(
    isLoading: false,
    isInitialLoad: false,
    word: 'ねこ',
    meaningTranslated: '고양이',
    exampleJp: 'ねこがいます。',
    diaryId: 'diary-1',
    wordIds: [1],
    examples: [
      for (var i = 0; i < 30; i++) {'jp': 'ねこがいます。', 'ko': '예문 $i'}
    ],
  );
  final events = <VocabularyDetailEvent>[];
  @override
  void add(VocabularyDetailEvent event) => events.add(event);
}
