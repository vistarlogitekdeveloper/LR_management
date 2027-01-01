// Warehouse, Accounts and Reports used to download every LR (7,586 on 1 January
// 2027, 23 MB) to show some cards and a few sums. Now the server filters, sorts
// and adds up, and these screens hold a page.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/api_exception.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/features/accounts/data/bulk_payment.dart';
import 'package:lr_management/features/accounts/providers/accounts_providers.dart';
import 'package:lr_management/features/accounts/screens/accounts_screen.dart';
import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/lr/data/lr_figures.dart';
import 'package:lr_management/features/lr/data/lr_repository.dart';
import 'package:lr_management/features/lr/providers/lr_providers.dart';
import 'package:lr_management/features/reports/providers/reports_providers.dart';
import 'package:lr_management/features/reports/screens/reports_screen.dart';
import 'package:lr_management/features/masters/data/transporters_repository.dart';
import 'package:lr_management/features/masters/providers/master_providers.dart';
import 'package:lr_management/features/warehouse/screens/warehouse_screen.dart';
import 'package:lr_management/shared/models/lr_models.dart';
import 'package:lr_management/shared/models/transporter.dart';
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

LorryReceipt _lr(
  int i, {
  String status = 'BOOKED',
  double freight = 20000,
  double advance = 0,
  bool sent = true,
  int version = 1,
}) => LorryReceipt.fromJson({
  'id': 'id$i',
  'number': 'LR/PUN/26-27/${'$i'.padLeft(5, '0')}',
  'lr_date': '2026-12-01',
  'entered_by': 'u1',
  'version': version,
  'freight': freight,
  'advance': advance,
  'sent_for_payment': sent,
  'status': {'code': status, 'label': status},
});

/// The server: filters and counts like the real one, and remembers what it was
/// asked.
class _Server extends LrRepository {
  _Server(this.all) : super(ApiClient(_MemTokens()), const {});

  List<LorryReceipt> all;
  final asked = <Map<String, dynamic>>[];
  int wholeLists = 0;
  int summaries = 0;
  bool seesRates = true;
  Object? fail;
  Completer<void>? gate;

  @override
  Future<({List<LorryReceipt> rows, int total})> page({
    Map<String, dynamic> query = const {},
    required int page,
    int limit = 50,
  }) async {
    asked.add({...query, 'page': page, 'limit': limit});
    await gate?.future;
    if (fail != null) throw fail!;
    final pay = PayFilter.values.firstWhere((p) => p.code == query['pay']);
    final hits = [
      for (final l in all)
        if ((query['status'] == null || l.status.code == query['status']) &&
            (query['sent_for_payment'] == null || l.sentForPayment) &&
            (query['q'] == null || l.number.contains('${query['q']}')) &&
            pay.matches(l))
          l,
    ];
    return (
      rows: hits.skip((page - 1) * limit).take(limit).toList(),
      total: hits.length,
    );
  }

  @override
  Future<PaymentsSummary> paymentsSummary() async {
    summaries++;
    final sent = all.where((l) => l.sentForPayment);
    int count(PayFilter p) => sent.where(p.matches).length;
    return PaymentsSummary(
      lrs: sent.length,
      advanceReceived: !seesRates
          ? null
          : sent.fold<double>(0, (n, l) => n + l.freight.advance),
      pendingBalance: !seesRates ? null : 1,
      awaitingAdvance: !seesRates ? null : count(PayFilter.awaitingAdvance),
      advancePaid: !seesRates ? null : count(PayFilter.awaitingBalance),
      fullyPaid: !seesRates ? null : count(PayFilter.paid),
    );
  }

  @override
  Future<LrFigures> figures() async {
    await gate?.future;
    if (fail != null) throw fail!;
    return LrFigures(
      lrs: all.length,
      lrsToday: 7,
      inTransit: 3,
      vistarMargin: 1234,
      routes: const [(name: 'Pune → Nashik', lrs: 12, freight: null)],
      vehicles: const [(name: 'MH14AB1234', lrs: 5, freight: null)],
      consignors: const [(name: 'ACME', lrs: 9, freight: 5000.0)],
    );
  }

  @override
  Future<List<({String id, String name})>> regions() async => const [
    (id: 'r1', name: 'Pune'),
  ];

  @override
  Future<List<LorryReceipt>> list({
    LrFilterParams filter = const LrFilterParams(),
    void Function(List<LorryReceipt> page)? onPage,
  }) async {
    wholeLists++;
    return all;
  }

  @override
  Future<LorryReceipt> markAdvancePaid(String id, int version) async {
    final at = all.indexWhere((l) => l.id == id);
    final paid = _lr(
      int.parse(id.substring(2)),
      advance: 18000,
      version: version + 1,
    );
    all = [...all]..[at] = paid;
    return paid;
  }
}

const _accounts = AppUser(
  id: 'u9',
  username: 'acc',
  role: UserRole.accounts,
  name: 'Accounts',
  permissions: [
    'LR_VIEW',
    'LR_PAYMENT',
    'REPORTS_VIEW',
    'VIEW_TRANSPORTER_RATE',
    'VIEW_VISTAR_MARGIN',
  ],
);

/// No MIS for them, so the app builds their Excel file.
const _admin = AppUser(
  id: 'u8',
  username: 'adm',
  role: UserRole.admin,
  name: 'Admin',
  permissions: ['LR_VIEW', 'REPORTS_VIEW', 'VIEW_TRANSPORTER_RATE'],
);

void main() {
  Future<ProviderContainer> open(
    WidgetTester tester,
    _Server server,
    Widget screen, {
    AppUser user = _accounts,
  }) async {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        currentUserProvider.overrideWith((ref) => user),
        lrRepositoryProvider.overrideWithValue(server),
        transportersRepositoryProvider.overrideWithValue(_NoTransporters()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: screen),
      ),
    );
    await tester.pump();
    return container;
  }

  Future<void> tick(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 40));
  }

  group('Warehouse', () {
    testWidgets('asks for a page of each stage and counts them all', (
      tester,
    ) async {
      final server = _Server([
        for (var i = 0; i < 60; i++) _lr(i),
        for (var i = 60; i < 63; i++) _lr(i, status: 'IN_TRANSIT'),
        _lr(99, status: 'CANCELLED'),
      ])..gate = Completer<void>();
      await open(tester, server, const WarehouseScreen());
      expect(find.text('Empty'), findsNothing, reason: 'not known yet');
      expect(find.textContaining('•'), findsNothing, reason: 'nor a count');

      server.gate!.complete();
      await tick(tester);
      expect(find.text('Booked  •  60'), findsOneWidget);
      expect(find.text('In Transit  •  3'), findsOneWidget);
      expect(find.text('Delivered  •  0'), findsOneWidget);
      expect(find.text('Empty'), findsOneWidget);
      expect(find.text('Showing 25 of 60'), findsOneWidget);
      expect(server.asked, hasLength(3));
      expect(server.asked.map((q) => q['limit']), everyElement(25));

      await tester.ensureVisible(find.text('Load more'));
      await tester.tap(find.text('Load more'));
      await tick(tester);
      expect(find.text('Showing 50 of 60'), findsOneWidget);
      expect(server.asked.last, {'status': 'BOOKED', 'page': 2, 'limit': 25});
      expect(server.wholeLists, 0);
      await close(tester);
    });

    testWidgets('a stage that could not be loaded says so', (tester) async {
      final server = _Server([_lr(1)])
        ..fail = ApiException(code: 'X', message: 'Down.', status: 500);
      await open(tester, server, const WarehouseScreen());
      await tick(tester);
      expect(find.text('Could not load the LRs'), findsNWidgets(3));
      expect(find.text('Empty'), findsNothing);
      server.fail = null;
      await tester.tap(find.text('Retry').first);
      await tick(tester);
      expect(find.text('Booked  •  1'), findsOneWidget);
      await close(tester);
    });
  });

  group('Accounts', () {
    List<LorryReceipt> mixed() => [
      for (var i = 0; i < 230; i++) _lr(i),
      for (var i = 230; i < 300; i++) _lr(i, advance: 18000),
      for (var i = 300; i < 310; i++) _lr(i, advance: 20000),
      _lr(999, sent: false),
    ];

    testWidgets('the server filters, searches and adds up', (tester) async {
      final server = _Server(mixed());
      await open(tester, server, const AccountsScreen());
      await tick(tester);
      expect(server.asked.single, {
        'sort': 'date',
        'dir': 'desc',
        'sent_for_payment': 'true',
        'search_transporter': 'true',
        'page': 1,
        'limit': 25,
      });
      expect(find.text('310 LRs'), findsOneWidget);
      for (final n in ['230', '70', '10']) {
        expect(find.text(n), findsOneWidget, reason: 'the totals');
      }

      await tester.tap(find.text('Awaiting Balance').first);
      await tick(tester);
      expect(server.asked.last['pay'], 'awaiting_balance');
      expect(find.text('70 of 310 LRs'), findsOneWidget);

      await tester.enterText(find.byType(TextField).first, '00231');
      await tick(tester);
      expect(server.asked.last['q'], '00231');
      expect(server.asked.last['pay'], 'awaiting_balance');
      expect(find.text('1 of 310 LRs'), findsOneWidget);
      expect(server.wholeLists, 0);
      await close(tester);
    });

    testWidgets('"select all" gets every LR of the view before it ticks', (
      tester,
    ) async {
      final server = _Server(mixed());
      final c = await open(tester, server, const AccountsScreen());
      await tick(tester);
      await tester.tap(find.text('Awaiting Advance').first);
      await tick(tester);
      expect(c.read(accountsPagesProvider).rows, hasLength(25));

      // One of the pages fails: nothing may be ticked.
      server.fail = ApiException(code: 'X', message: 'Down.', status: 500);
      await tester.tap(find.byKey(const ValueKey('bulk-select-all')));
      await tick(tester);
      expect(c.read(accountsSelectionProvider), isEmpty);
      expect(find.textContaining('so none was selected'), findsOneWidget);

      server.fail = null;
      await tester.tap(find.byKey(const ValueKey('bulk-select-all')));
      await tick(tester);
      expect(c.read(accountsSelectionProvider), hasLength(230));
      expect(find.text('230 selected'), findsOneWidget);
      expect(find.text('Mark Advance Paid (230)'), findsOneWidget);
      expect(server.asked.last['limit'], 200, reason: 'in large pages');
      // The cards stay few, however many are loaded.
      expect(
        find.textContaining('LR/PUN/26-27/').evaluate().length,
        lessThan(60),
      );
      await close(tester);
    });

    testWidgets('a paid LR leaves its filter, and the totals follow', (
      tester,
    ) async {
      final server = _Server(mixed());
      final c = await open(tester, server, const AccountsScreen());
      await tick(tester);
      await tester.tap(find.text('Awaiting Advance').first);
      await tick(tester);
      final before = server.summaries;
      await c.read(lrListProvider.notifier).markAdvancePaid('id3', 1);
      await tester.pump();
      final pages = c.read(accountsPagesProvider);
      expect(pages.total, 229);
      expect(pages.rows.any((l) => l.id == 'id3'), isFalse);
      await tester.pump(const Duration(seconds: 2));
      await tick(tester);
      expect(server.summaries, before + 1);
      expect(find.text('229 of 310 LRs'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a refresh keeps the rows that were scrolled to', (
      tester,
    ) async {
      final server = _Server(mixed());
      final c = await open(tester, server, const AccountsScreen());
      await tick(tester);
      final notifier = c.read(accountsPagesProvider.notifier);
      await notifier.loadMore();
      await notifier.loadMore();
      expect(c.read(accountsPagesProvider).rows, hasLength(75));
      await notifier.refresh(force: true);
      expect(
        c.read(accountsPagesProvider).rows.length,
        greaterThanOrEqualTo(75),
        reason: 'a ticked LR must not drop out of the view',
      );
      await notifier.loadMore();
      final ids = c.read(accountsPagesProvider).rows.map((l) => l.id);
      expect(ids.toSet().length, ids.length, reason: 'and none comes twice');
      await close(tester);
    });

    testWidgets('who may not see the amounts sees no figures either', (
      tester,
    ) async {
      final server = _Server(mixed())..seesRates = false;
      await open(tester, server, const AccountsScreen());
      await tick(tester);
      expect(find.text('–'), findsNWidgets(5));
      await close(tester);
    });

    test('an older server that ignores the payment filter is not believed', () {
      final api = ApiClient(_MemTokens());
      api.dio.interceptors.insert(
        0,
        InterceptorsWrapper(
          onRequest: (o, h) => h.resolve(
            Response(
              requestOptions: o,
              statusCode: 200,
              data: {
                'success': true,
                'data': <Object>[],
                'meta': {'page': 1, 'limit': 25, 'total': 5803, 'pages': 233},
              },
            ),
          ),
        ),
      );
      final repo = LrRepository(api, const {});
      expect(
        repo.page(query: const {'pay': 'paid'}, page: 1),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'LR_PAGING_UNSUPPORTED',
          ),
        ),
      );
      expect(
        repo.page(page: 1).then((p) => p.total),
        completion(5803),
        reason: 'without that filter it may answer',
      );
    });
  });

  group('Reports', () {
    testWidgets('shows the server\'s figures and downloads no LRs', (
      tester,
    ) async {
      final server = _Server([for (var i = 0; i < 40; i++) _lr(i)])
        ..gate = Completer<void>();
      await open(tester, server, const ReportsScreen());
      expect(find.text('Total LRs'), findsNothing, reason: 'not known yet');
      server.gate!.complete();
      await tick(tester);
      expect(find.text('Total LRs'), findsOneWidget);
      expect(find.text('40'), findsWidgets);
      expect(find.text('Pune → Nashik'), findsOneWidget);
      await tester.tap(find.text('Accounts'));
      await tester.pumpAndSettle();
      expect(find.text('Margin (total)'), findsOneWidget);
      expect(server.wholeLists, 0);
      await close(tester);
    });

    testWidgets('figures that could not be loaded can be tried again', (
      tester,
    ) async {
      final server = _Server([_lr(1)])
        ..fail = ApiException(code: 'X', message: 'Down.', status: 500);
      await open(tester, server, const ReportsScreen());
      await tick(tester);
      expect(find.text('Could not load the figures'), findsOneWidget);
      server.fail = null;
      await tester.tap(find.text('Retry'));
      await tick(tester);
      expect(find.text('Total LRs'), findsOneWidget);
      await close(tester);
    });

    testWidgets('an Excel file of the app gets every LR when it is asked for', (
      tester,
    ) async {
      final server = _Server([for (var i = 0; i < 40; i++) _lr(i)]);
      final c = await open(tester, server, const ReportsScreen(), user: _admin);
      await tick(tester);
      await tester.tap(find.text('Download Excel'));
      await tick(tester);
      expect(find.text('40 of 40 LRs will be exported.'), findsOneWidget);
      expect(server.wholeLists, 0);
      expect(await c.read(lrsForExportProvider)(null), hasLength(40));
      expect(server.wholeLists, 1);
      await close(tester);
    });
  });
}

class _NoTransporters implements TransportersRepository {
  @override
  Future<List<Transporter>> list({String? query}) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
