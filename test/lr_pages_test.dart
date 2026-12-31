// The LR list asks the server for one page at a time. Real chain
// screen -> LrPagesNotifier -> LrRepository, faking only the HTTP transport.
import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/core/network/api_client.dart';
import 'package:lr_management/core/network/api_providers.dart';
import 'package:lr_management/core/network/token_storage.dart';
import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/lookups/data/lookup_value.dart';
import 'package:lr_management/features/lookups/providers/lookups_provider.dart';
import 'package:lr_management/features/lr/data/lr_repository.dart';
import 'package:lr_management/features/lr/providers/lr_pages_provider.dart';
import 'package:lr_management/features/lr/providers/lr_providers.dart';
import 'package:lr_management/features/lr/screens/lr_list_screen.dart';
import 'package:lr_management/features/masters/data/routes_repository.dart';
import 'package:lr_management/features/masters/providers/master_providers.dart';
import 'package:lr_management/features/reports/data/reports_repository.dart';
import 'package:lr_management/shared/models/lr_models.dart';
import 'package:lr_management/shared/models/route_master.dart';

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

Map<String, dynamic> _row(int i, {String status = 'BOOKED'}) => {
  'id': 'id$i',
  'number': 'LR/PUN/${'$i'.padLeft(5, '0')}',
  'lr_date': '2026-12-01',
  'status': {'code': status, 'label': status},
};

/// A small LR server: pages [rows], and can fail, hang or predate paging.
class _Server implements HttpClientAdapter {
  _Server(int n) : rows = [for (var i = 0; i < n; i++) _row(i)];
  final List<Map<String, dynamic>> rows;
  final asked = <Map<String, dynamic>>[];
  bool fail = false;
  bool old = false;

  /// A search for this text is answered only when [release] completes.
  String? slowQuery;
  final release = Completer<void>();

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<List<int>>? _,
    Future<void>? _,
  ) async {
    ResponseBody json(Object body, [int status = 200]) =>
        ResponseBody.fromString(
          jsonEncode(body),
          status,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
    if (o.path.endsWith('/regions')) {
      return json({
        'success': true,
        'data': [
          {'id': 'r1', 'name': 'PUNE', 'lr_count': 2},
        ],
      });
    }
    if (o.method == 'DELETE') return json({'success': true, 'data': null});
    final q = {...o.queryParameters};
    asked.add(q);
    if (slowQuery != null && q['q'] == slowQuery) await release.future;
    if (fail) return json({'success': false, 'error': 'boom'}, 400);
    final match = [
      for (final r in rows)
        if (q['q'] == null || '${r['number']}'.contains('${q['q']}')) r,
    ];
    final page = q['page'] as int? ?? 1;
    final limit = q['limit'] as int;
    return json({
      'success': true,
      'data': match.skip((page - 1) * limit).take(limit).toList(),
      'meta': old ? {'next_cursor': null} : {'total': match.length},
    });
  }
}

LrRepository _repo(_Server server) {
  final api = ApiClient(_MemTokens());
  api.dio.httpClientAdapter = server;
  return LrRepository(api, const {});
}

/// No HTTP: Dio's real async work does not finish under a widget test's clock.
class _FakeRepo extends LrRepository {
  _FakeRepo(this.count) : super(ApiClient(_MemTokens()), const {});
  final int count;
  final asked = <(Map<String, dynamic>, int)>[];

  @override
  Future<({List<LorryReceipt> rows, int total})> page({
    Map<String, dynamic> query = const {},
    required int page,
    int limit = 50,
  }) async {
    asked.add((query, page));
    final from = (page - 1) * limit;
    return (
      rows: [for (var i = from; i < count && i < from + limit; i++) _lr(i)],
      total: count,
    );
  }

  @override
  Future<List<({String id, String name})>> regions() async => [
    (id: 'r1', name: 'PUNE'),
  ];
}

class _NoRoutes implements RoutesRepository {
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  Future<List<RouteMaster>> list({String? query}) async => const [];
}

LorryReceipt _lr(int i, {String status = 'BOOKED'}) =>
    LorryReceipt.fromJson(_row(i, status: status));

void main() {
  late StreamController<LrChange> changes;
  setUp(() => changes = StreamController<LrChange>.broadcast());
  tearDown(() => changes.close());

  Future<LrPagesNotifier> open(
    _Server server, {
    LrFilter filter = const LrFilter(),
  }) async {
    final n = LrPagesNotifier(
      _repo(server),
      filter,
      null,
      changes: changes.stream,
    );
    addTearDown(n.dispose);
    await n.refresh();
    return n;
  }

  List<String> ids(LrPagesNotifier n) => [
    // ignore: invalid_use_of_protected_member
    for (final r in n.state.rows) r.id,
  ];
  // ignore: invalid_use_of_protected_member
  LrPages st(LrPagesNotifier n) => n.state;

  test('the filters and the sort become the server query', () {
    final q = lrPageQuery(
      LrFilter(
        query: ' endurance ',
        status: LrStatus.inTransit,
        route: 'Chakan → Hosur',
        region: 'r1',
        fromDate: DateTime(2026, 1, 5),
        toDate: DateTime(2026, 12, 31),
        specialOnly: true,
      ),
      (by: LrSort.consignor, ascending: true),
    );
    expect(q, {
      'q': 'endurance',
      'status': 'IN_TRANSIT',
      'from_city': 'Chakan',
      'to_city': 'Hosur',
      'region_id': 'r1',
      'from_date': '2026-01-05',
      'to_date': '2026-12-31',
      'special': 'true',
      'sort': 'consignor',
      'dir': 'asc',
    });
    expect(lrPageQuery(const LrFilter(), null), isEmpty);
  });

  test('opens with one page of 50 and adds pages to the end', () async {
    final server = _Server(120);
    final n = await open(server);
    expect(server.asked, hasLength(1));
    expect((ids(n).length, st(n).total, st(n).hasMore), (50, 120, true));
    await n.loadMore();
    await n.loadMore();
    expect((ids(n).length, st(n).hasMore), (120, false));
    await n.loadMore();
    expect(server.asked, hasLength(3), reason: 'nothing left to ask for');
    expect(ids(n).toSet(), hasLength(120));
  });

  test('a new LR on the server between pages is not shown twice', () async {
    final server = _Server(80);
    final n = await open(server);
    server.rows.insert(0, _row(999));
    await n.loadMore();
    expect(ids(n).toSet().length, ids(n).length);
    expect(ids(n), containsAll([for (var i = 0; i < 80; i++) 'id$i']));
  });

  test('deleting a loaded LR does not skip one on the next page', () async {
    final server = _Server(120);
    final n = await open(server);
    server.rows.removeAt(3);
    changes.add(const LrChange.removed('id3'));
    await Future<void>.delayed(Duration.zero);
    expect((ids(n).length, st(n).total), (49, 119));
    while (st(n).hasMore) {
      await n.loadMore();
    }
    expect(ids(n), hasLength(119));
    expect(ids(n), contains('id50'));
  });

  test('a late answer to an older search is dropped', () async {
    final server = _Server(60)..slowQuery = '0000';
    final n = await open(server);
    n.setFilter(const LrFilter(query: '0000'));
    n.setFilter(const LrFilter(query: '00042'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ids(n), ['id42']);
    server.release.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(ids(n), ['id42']);
  });

  test('a failed refresh keeps the rows; a failed search does not', () async {
    final server = _Server(60);
    final n = await open(server);
    server.fail = true;
    await n.refresh(force: true);
    expect((ids(n).length, st(n).error != null), (50, true));
    n.setFilter(const LrFilter(query: 'x'));
    await n.refresh();
    expect((ids(n).length, st(n).error != null), (0, true));
  });

  test('a failed next page waits for Retry', () async {
    final server = _Server(120);
    final n = await open(server);
    server.fail = true;
    await n.loadMore();
    expect(st(n).moreError, isNotNull);
    server.fail = false;
    await n.loadMore();
    expect(ids(n), hasLength(50));
    await n.loadMore(retry: true);
    expect((ids(n).length, st(n).moreError), (100, null));
  });

  test('a saved LR is updated in place, or leaves a filter it no longer '
      'matches', () async {
    final server = _Server(10);
    final n = await open(
      server,
      filter: const LrFilter(status: LrStatus.booked),
    );
    changes.add(LrChange.saved(_lr(2)));
    await Future<void>.delayed(Duration.zero);
    expect(ids(n), hasLength(10));
    changes.add(LrChange.saved(_lr(2, status: 'DELIVERED')));
    await Future<void>.delayed(Duration.zero);
    expect((ids(n).contains('id2'), st(n).total), (false, 9));
  });

  test('a burst of new LRs reloads once', () async {
    final server = _Server(10);
    await open(server);
    for (var i = 20; i < 25; i++) {
      server.rows.insert(0, _row(i));
      changes.add(LrChange.saved(_lr(i), isNew: true));
    }
    await Future<void>.delayed(const Duration(milliseconds: 700));
    expect(server.asked, hasLength(2));
  });

  test('a server without paging is an error, not a wrong list', () async {
    final n = await open(_Server(10)..old = true);
    expect(ids(n), isEmpty);
    expect('${st(n).error}', contains('update'));
  });

  test('a write does not download the full list, and is announced', () async {
    final server = _Server(10);
    final seen = <LrChange>[];
    final n = LrNotifier(_repo(server), null, onChange: seen.add);
    addTearDown(n.dispose);
    await n.remove('id1');
    expect(seen.single.id, 'id1');
    expect(server.asked.where((q) => q.containsKey('limit')), isEmpty);
    await n.refreshIfLoaded();
    expect(server.asked.where((q) => q.containsKey('limit')), isEmpty);
  });

  test('lookups arriving late do not download the full list twice', () async {
    final server = _Server(10);
    final lookups = Completer<Map<String, List<LookupValue>>>();
    final api = ApiClient(_MemTokens())..dio.httpClientAdapter = server;
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        currentUserProvider.overrideWith((ref) => null),
        lookupsProvider.overrideWith((ref) => lookups.future),
      ],
    );
    addTearDown(container.dispose);
    container.listen(lrListProvider, (_, _) {});
    final load = container.read(lrListProvider.notifier).refresh();
    lookups.complete(const {});
    await load;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(container.read(lrListProvider), hasLength(10));
    expect(server.asked, hasLength(1));
  });

  test('dashboard cards: hidden figures stay null', () {
    final s = DashboardSummary.fromJson({
      'top_customers': [
        {'customer': 'Acme', 'lr_count': 2, 'total_freight': 900},
      ],
      'margin': {
        'mtd': {'amount': 125.5, 'lr_count': 3},
        'total': {'amount': 9999, 'lr_count': 70},
      },
    });
    expect(s.topCustomers, [(name: 'Acme', freight: 900.0)]);
    expect(s.marginMtd, (amount: 125.5, lrCount: 3));
    final hidden = DashboardSummary.fromJson({
      'top_customers': null,
      'margin': null,
    });
    expect((hidden.topCustomers, hidden.marginMtd), (null, null));
  });

  testWidgets('screen: total, sort by header, load more', (tester) async {
    tester.view.physicalSize = const Size(1500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo(120);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => null),
          lrRepositoryProvider.overrideWithValue(repo),
          routesProvider.overrideWith((ref) => RoutesNotifier(_NoRoutes())),
        ],
        child: const MaterialApp(home: LrListScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('120 records', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Showing 50 of 120'), findsOneWidget);

    await tester.tap(find.text('LR Number'));
    await tester.pumpAndSettle();
    expect((repo.asked.last.$1['sort'], repo.asked.last.$2), ('number', 1));

    final box = find.byType(TextField).first;
    await tester.enterText(box, 'abc');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(repo.asked.last.$1['q'], 'abc');
    ProviderScope.containerOf(
      tester.element(find.byType(LrListScreen)),
    ).read(lrFilterProvider.notifier).state = const LrFilter(
      status: LrStatus.delivered,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(box).controller!.text, isEmpty);

    await tester.ensureVisible(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('Showing 100 of 120'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
