import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kakikaki/features/points/data/points_repository.dart';
import 'package:kakikaki/features/points/domain/points_summary.dart';
import 'package:kakikaki/features/points/presentation/page/points_page.dart';
import 'package:kakikaki/features/points/presentation/widget/points_history_receipt.dart';
import 'package:kakikaki/l10n/app_localizations.dart';

void main() {
  testWidgets('shows unlimited points without a top-up action', (tester) async {
    await _open(
      tester,
      PointsPage(
        loadSummary: () async => const PointsSummary(
          balance: 0,
          isUnlimited: true,
          entries: [],
        ),
      ),
    );

    expect(find.text('∞'), findsOneWidget);
    expect(find.text('충전하기'), findsNothing);
    expect(find.text('포인트 내역'), findsOneWidget);
  });

  testWidgets('shows points and signed receipts with a fixed top-up action',
      (tester) async {
    await _open(
      tester,
      PointsPage(
        loadSummary: () async => PointsSummary(
          balance: 2500,
          entries: [
            _entry('grant', 25, PointEntryKind.adminGrant, 2500),
            _entry('review', -1, PointEntryKind.diaryFeedback, 2475),
          ],
        ),
      ),
    );

    expect(find.text('포인트 관리'), findsOneWidget);
    expect(find.text('잔여 포인트'), findsOneWidget);
    expect(find.text('2,500 포인트'), findsOneWidget);
    expect(find.text('포인트 내역'), findsOneWidget);
    expect(find.byType(PointsHistoryReceipt), findsOneWidget);
    expect(find.text('관리자 포인트 지급'), findsOneWidget);
    expect(find.text('+25'), findsOneWidget);
    expect(find.text('-1'), findsOneWidget);
    expect(find.text('거래 후 잔액 2,475'), findsOneWidget);

    await tester.tap(find.text('충전하기'));
    await tester.pumpAndSettle();
    expect(
      find.text('포인트 충전은 결제 기능이 연결되면 이용할 수 있습니다.'),
      findsOneWidget,
    );
  });

  testWidgets('loads additional history without repeating receipt rows',
      (tester) async {
    final offset = <int>[];
    final records = List.generate(
      PointsRepository.historyPageSize,
      (index) => _entry('$index', -1, PointEntryKind.diaryFeedback, 50 - index),
    );
    await _open(
      tester,
      PointsPage(
        loadSummary: () async => PointsSummary(balance: 50, entries: records),
        loadHistory: (nextOffset) async {
          offset.add(nextOffset);
          return [
            records.last,
            _entry('start', 51, PointEntryKind.initial, 51)
          ];
        },
      ),
    );

    final charge = find.text('충전하기');
    final chargePosition = tester.getTopLeft(charge);
    final showMore = find.text('더보기');
    await tester.scrollUntilVisible(showMore, 450);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(charge), chargePosition);

    await tester.tap(showMore);
    await tester.pumpAndSettle();

    expect(offset, [PointsRepository.historyPageSize]);
    final receipt =
        tester.widget<PointsHistoryReceipt>(find.byType(PointsHistoryReceipt));
    expect(receipt.entries.map((entry) => entry.id), [
      ...records.map((entry) => entry.id),
      'start',
    ]);
    expect(showMore, findsNothing);
  });

  testWidgets('retries balance and shows an empty receipt', (tester) async {
    var attempts = 0;
    await _open(
      tester,
      PointsPage(loadSummary: () async {
        if (++attempts == 1) throw StateError('temporarily unavailable');
        return const PointsSummary(balance: 0, entries: []);
      }),
    );

    expect(find.text('포인트 정보를 불러오지 못했습니다.'), findsOneWidget);
    await tester.tap(find.text('재시도'));
    await tester.pumpAndSettle();
    expect(find.text('0 포인트'), findsOneWidget);
    expect(find.text('포인트 내역이 없습니다.'), findsOneWidget);
  });
}

PointEntry _entry(String id, int amount, PointEntryKind kind, int after) =>
    PointEntry(
      id: id,
      amount: amount,
      kind: kind,
      balanceAfter: after,
      createdAt: DateTime(2026, 12, 3, 10, 30),
    );

Future<void> _open(WidgetTester tester, PointsPage page) async {
  await tester.pumpWidget(MaterialApp(
    home: page,
    locale: const Locale('ko'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
  ));
  await tester.pumpAndSettle();
}
