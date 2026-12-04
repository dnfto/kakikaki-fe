import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/app/domain/entity/user.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/core/domain/model/jlpt_level.dart';
import 'package:kakikaki/core/domain/model/part_of_speech.dart';
import 'package:kakikaki/features/study/domain/model/folder.dart';
import 'package:kakikaki/features/study/domain/repository/study_repository.dart';
import 'package:kakikaki/features/vocabulary/domain/enum/vocabulary_type.dart';
import 'package:kakikaki/features/vocabulary/domain/model/vocabulary_entry.dart';
import 'package:kakikaki/features/vocabulary/presentation/bloc/list/vocabulary_list_bloc.dart';
import 'package:kakikaki/features/vocabulary/presentation/page/vocabulary_list_page.dart';
import 'package:kakikaki/features/vocabulary/presentation/widget/vocabulary_list_item_card.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  testWidgets('vocabulary selection keeps card layout and warns before moving',
      (tester) async {
    getIt.registerSingleton<GlobalBloc>(_GlobalBloc());
    final study = _StudyRepository();
    final vocabulary = _VocabularyBloc(study);
    getIt.registerSingleton<VocabularyListBloc>(vocabulary);
    addTearDown(() async {
      await getIt.unregister<VocabularyListBloc>();
      await getIt.unregister<GlobalBloc>();
      await vocabulary.close();
      await vocabulary.commonCubit.close();
    });

    const toastChannel = MethodChannel('PonnamKarthik/fluttertoast');
    final messenger = tester.binding.defaultBinaryMessenger;
    final toasts = <String>[];
    messenger.setMockMethodCallHandler(toastChannel, (call) async {
      if (call.method == 'showToast') {
        expect(call.arguments['fontSize'], 16.0);
        toasts.add(call.arguments['msg'] as String);
      }
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(toastChannel, null));

    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, __) => const VocabularyListPage()),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
    ));
    await tester.pumpAndSettle();

    final card = find.byType(VocabularyListItemCard);
    final initialRect = tester.getRect(card);
    expect(find.widgetWithIcon(FloatingActionButton, Icons.checklist_rounded),
        findsOneWidget);
    final selectionButton =
        find.widgetWithIcon(FloatingActionButton, Icons.checklist_rounded);
    final originalPosition = tester.getCenter(selectionButton);
    await tester.tap(selectionButton);
    await tester.pumpAndSettle();
    expect(tester.getRect(card), initialRect);
    expect(vocabulary.state.isSelectionMode, isTrue);

    final folder =
        find.widgetWithIcon(FloatingActionButton, Icons.folder_rounded);
    final delete =
        find.widgetWithIcon(FloatingActionButton, Icons.delete_outline);
    final close = find.widgetWithIcon(FloatingActionButton, Icons.close);
    expect(tester.getCenter(close), originalPosition);
    expect(tester.getCenter(folder).dx, originalPosition.dx);
    expect(tester.getCenter(delete).dx, originalPosition.dx);
    expect(tester.getCenter(folder).dy, lessThan(originalPosition.dy));
    expect(tester.getCenter(delete).dy, lessThan(tester.getCenter(folder).dy));
    await tester.tap(folder);
    await tester.pumpAndSettle();
    expect(toasts, ['1개 이상의 카드를 선택해 주세요']);
    expect(study.folderLoads, 1);

    await tester.tap(find.descendant(
      of: card,
      matching: find.byIcon(Icons.check_rounded),
    ));
    await tester.pumpAndSettle();
    expect(vocabulary.state.selectedItemIds, {'study-1'});
    expect(tester.getRect(card), initialRect);

    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(vocabulary.state.isSelectionMode, isFalse);
    expect(vocabulary.state.selectedItemIds, isEmpty);
    expect(tester.getRect(card), initialRect);
  });
}

class _GlobalBloc extends Fake implements GlobalBloc {
  @override
  final state = const GlobalState(
    isLoggedIn: true,
    user: User(id: 'member-1'),
    coachMarkVocabularyDone: true,
  );

  @override
  Stream<GlobalState> get stream => const Stream.empty();
}

class _StudyRepository extends Fake implements StudyRepository {
  int folderLoads = 0;

  @override
  Future<List<Folder>> loadFolders({required String userId}) async {
    folderLoads++;
    return [];
  }
}

class _VocabularyBloc extends VocabularyListBloc {
  _VocabularyBloc(super.studyRepository) {
    const entry = VocabularyEntry(
      id: 1,
      word: '日記',
      reading: 'にっき',
      pos: PartOfSpeech.noun,
      meaningTranslated: '일기',
      exampleJp: '',
      exampleTranslated: '',
      exampleEn: '',
      level: JLPTLevel.n5,
      type: VocabularyType.word,
      studyItemId: 'study-1',
    );
    emit(state.copyWith(allItems: [entry], filteredItems: [entry]));
  }
}
