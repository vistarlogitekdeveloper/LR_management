// The dashboard without its figures: for somebody who may not see them, and when
// they could not be loaded, the newest LRs are still there.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/api_exception.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/dashboard/screens/dashboard_screen.dart';
import 'package:lr_management/features/lr/data/lr_repository.dart';
import 'package:lr_management/features/lr/providers/lr_providers.dart';
import 'package:lr_management/features/reports/data/reports_repository.dart';
import 'package:lr_management/features/reports/providers/reports_providers.dart';
import 'package:lr_management/shared/models/lr_models.dart';
import 'package:lr_management/shared/models/user.dart';

class _MemTokens implements TokenStorage {
  @override
  Future<void> clear() async {}
  @override
  Future<String?> readAccess() async => 'test';
  @override
  Future<String?> readRefresh() async => 'test';
  @override
  Future<void> write({required String access, required String refresh}) async {}
}

LorryReceipt _lr(int i) => LorryReceipt.fromJson({
  'id': 'id$i',
  'number': 'LR/PUN/26-27/${'$i'.padLeft(5, '0')}',
  'lr_date': '2026-12-01',
  'entered_by': 'u1',
  'status': {'code': 'BOOKED', 'label': 'Booked'},
});

class _Repo extends LrRepository {
  _Repo() : super(ApiClient(_MemTokens()), const {});

  final _all = [for (var i = 0; i < 900; i++) _lr(i)];

  @override
  Future<({List<LorryReceipt> rows, int total})> page({
    Map<String, dynamic> query = const {},
    required int page,
    int limit = 50,
  }) async => (rows: _all.take(limit).toList(), total: _all.length);
}

class _Reports implements ReportsRepository {
  _Reports(this.error);
  final Object error;

  @override
  Future<DashboardSummary> dashboard() async => throw error;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _operator = AppUser(
  id: 'u1',
  username: 'op',
  role: UserRole.operator,
  name: 'Op One',
  permissions: ['LR_VIEW', 'LR_CREATE', 'LR_EDIT', 'VIEW_TRANSPORTER_RATE'],
);

void main() {
  void desktop(WidgetTester tester) {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  }

  Future<void> tick(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('Dashboard', () {
    Future<void> show(WidgetTester tester, Object error) async {
      desktop(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            currentUserProvider.overrideWith((ref) => _operator),
            lrRepositoryProvider.overrideWithValue(_Repo()),
            reportsRepositoryProvider.overrideWithValue(_Reports(error)),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tick(tester);
    }

    testWidgets('someone without "View reports" still gets their recent LRs', (
      tester,
    ) async {
      await show(
        tester,
        ApiException(code: 'FORBIDDEN', message: 'No.', status: 403),
      );
      expect(find.text('Recent Lorry Receipts'), findsOneWidget);
      expect(find.text('LR/PUN/26-27/00000'), findsOneWidget);
      expect(find.textContaining('Could not load'), findsNothing);
      expect(
        find.text('LRs Booked'),
        findsNothing,
        reason: 'the figures are what the permission withholds',
      );
      expect(find.text('Top Customers'), findsNothing);
      await close(tester);
    });

    testWidgets('a failed summary costs the figures, not the page', (
      tester,
    ) async {
      await show(
        tester,
        ApiException(code: 'X', message: 'Down.', status: 500),
      );
      expect(find.text('Recent Lorry Receipts'), findsOneWidget);
      expect(find.text('LR/PUN/26-27/00000'), findsOneWidget);
      expect(find.text('Could not load the figures'), findsOneWidget);
      await close(tester);
    });
  });
}
