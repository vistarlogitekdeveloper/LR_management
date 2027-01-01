// Profit & Loss took the calendar year for the financial year: from January to
// March it offered the year that only starts in April, an empty file.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/lr/data/lr_figures.dart';
import 'package:lr_management/features/lr/providers/lr_pages_provider.dart';
import 'package:lr_management/features/reports/data/reports_repository.dart';
import 'package:lr_management/features/reports/providers/reports_providers.dart';
import 'package:lr_management/features/reports/screens/reports_screen.dart';
import 'package:lr_management/shared/models/user.dart';

const _accounts = AppUser(
  id: 'u9',
  username: 'acc',
  role: UserRole.accounts,
  name: 'Accounts',
  permissions: [
    'LR_VIEW',
    'REPORTS_VIEW',
    'VIEW_TRANSPORTER_RATE',
    'VIEW_VISTAR_MARGIN',
  ],
);

/// Remembers which period it was asked for. No file comes back.
class _Reports implements ReportsRepository {
  final asked = <({String? month, String? year})>[];

  @override
  Future<List<int>> profitLossXlsx({
    String? regionId,
    String? month,
    String? year,
    String? from,
    String? to,
  }) async {
    asked.add((month: month, year: year));
    throw StateError('no file in a test');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<_Reports> open(WidgetTester tester, DateTime today) async {
    tester.view.physicalSize = const Size(1500, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reports = _Reports();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => _accounts),
          reportsRepositoryProvider.overrideWithValue(reports),
          reportsTodayProvider.overrideWithValue(today),
          lrFiguresProvider.overrideWith((ref) async => const LrFigures()),
          lrRegionsProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: ReportsScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    return reports;
  }

  Future<void> choose(WidgetTester tester, String shown, String option) async {
    await tester.ensureVisible(find.text(shown));
    await tester.tap(find.text(shown));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(option).last);
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  Future<void> download(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Download P&L (Excel)'));
    await tester.tap(find.text('Download P&L (Excel)'));
    await tester.pump();
  }

  for (final (today, year) in [
    (DateTime(2026, 12, 31), 2026),
    (DateTime(2027, 1, 1), 2026),
    (DateTime(2027, 3, 31), 2026),
    (DateTime(2027, 4, 1), 2027),
  ]) {
    testWidgets('on $today it starts with April $year', (tester) async {
      final reports = await open(tester, today);
      expect(
        find.textContaining('Apr $year – Mar ${year + 1}'),
        findsOneWidget,
      );
      await download(tester);
      expect(reports.asked, [(month: null, year: '$year')]);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });
  }

  testWidgets('a month is the one of that financial year', (tester) async {
    final reports = await open(tester, DateTime(2027, 1, 15));
    await choose(tester, 'Full year (FY)', 'January 2027');
    expect(find.textContaining('(Excel) for January 2027'), findsOneWidget);
    await download(tester);
    expect(reports.asked.last, (month: '2027-01', year: null));
    await tester.pumpAndSettle(const Duration(seconds: 5));

    await choose(tester, 'January 2027', 'December 2026');
    await download(tester);
    expect(reports.asked.last, (month: '2026-12', year: null));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('an earlier year moves the month with it', (tester) async {
    final reports = await open(tester, DateTime(2027, 1, 15));
    await choose(tester, 'Full year (FY)', 'January 2027');
    await choose(tester, '2026–27', '2025–26');
    expect(find.textContaining('(Excel) for January 2026'), findsOneWidget);
    await download(tester);
    expect(reports.asked.last, (month: '2026-01', year: null));
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}
