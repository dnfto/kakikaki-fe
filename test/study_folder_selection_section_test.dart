import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/study/presentation/widgets/study_folder_selection_section.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  testWidgets('practice test opens from below the create folder button',
      (tester) async {
    var opens = 0;
    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ko'),
      home: Scaffold(
        body: StudyFolderSelectionSection(
          folders: const [],
          isPremium: false,
          onTapUncategorized: () {},
          onTapFolder: (_) {},
          onCreateFolder: () {},
          onOpenMockExam: () => opens++,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final createFolder = find.text('새 폴더 만들기');
    final practiceTest = find.text('모의고사 풀기');
    expect(tester.getBottomLeft(createFolder).dy,
        lessThan(tester.getTopLeft(practiceTest).dy));
    await tester.tap(practiceTest);
    expect(opens, 1);
  });
}
