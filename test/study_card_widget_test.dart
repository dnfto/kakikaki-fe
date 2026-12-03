import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/app/bloc/global_bloc.dart';
import 'package:kakikaki/core/config/injector.dart';
import 'package:kakikaki/features/study/domain/model/study_entry.dart';
import 'package:kakikaki/features/study/presentation/widgets/study_card_widget.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

class _StudyGlobalBloc extends Fake implements GlobalBloc {
  @override
  GlobalState get state => const GlobalState();
}

void main() {
  testWidgets('renders readings in meanings and Japanese examples',
      (tester) async {
    const meaning = '[道](みち)를 안내하는 일';
    const example = '[駅](えき)まで。';
    final entry = StudyEntry.fromJson({
      'word': 'あんない',
      'meaning_translated': meaning,
      'example_jp': example,
    });
    getIt.registerSingleton<GlobalBloc>(_StudyGlobalBloc());
    addTearDown(() => getIt.unregister<GlobalBloc>());

    await tester.pumpWidget(MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: StudyCardWidget(
          entry: entry,
          flipAnimation: const AlwaysStoppedAnimation(1.0),
          isFlipped: true,
          onTap: () {},
          examples: const [],
          isLoadingExamples: false,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('みち'), findsOneWidget);
    expect(find.text('えき'), findsOneWidget);
    expect(find.textContaining('[道]'), findsNothing);
  });
}
