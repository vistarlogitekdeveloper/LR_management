import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/debouncer.dart';
import '../../../shared/models/lr_models.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/lr_figures.dart';
import '../data/lr_repository.dart';
import 'lr_providers.dart';

// The LR list, one page at a time (23 Dec 2026). The server searches, filters
// and sorts; the app holds only the rows scrolled to so far. Since January 2027
// Warehouse and Accounts work the same way, with lists of their own.

/// Columns the list can be sorted by (a tap on the header). The names are the
/// server's sort keys.
enum LrSort {
  number,
  date,
  consignor,
  consignee,
  vehicle,
  route,
  freight,
  status,
}

/// The header sort; null is the server's newest-first order.
final lrSortProvider = StateProvider<({LrSort by, bool ascending})?>(
  (ref) => null,
);

/// The query for `GET /lrs?page=` that [filter] and the sort stand for.
Map<String, dynamic> lrPageQuery(
  LrFilter filter,
  ({LrSort by, bool ascending})? sort,
) {
  String ymd(DateTime d) =>
      '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  final cities = filter.route?.split(' → ');
  return {
    if (filter.query.trim().isNotEmpty) 'q': filter.query.trim(),
    if (filter.status != null) 'status': filter.status!.code,
    if (cities != null && cities.length == 2) ...{
      'from_city': cities[0],
      'to_city': cities[1],
    },
    if (filter.region != null) 'region_id': filter.region,
    if (filter.fromDate != null) 'from_date': ymd(filter.fromDate!),
    if (filter.toDate != null) 'to_date': ymd(filter.toDate!),
    if (filter.specialOnly) 'special': 'true',
    if (sort != null) ...{
      'sort': sort.by.name,
      'dir': sort.ascending ? 'asc' : 'desc',
    },
  };
}

class LrPages {
  const LrPages({
    this.rows = const [],
    this.total = 0,
    this.loading = false,
    this.loadingMore = false,
    this.hasMore = false,
    this.error,
    this.moreError,
  });

  /// The rows loaded so far, in the server's order.
  final List<LorryReceipt> rows;

  /// How many LRs match in all, loaded or not.
  final int total;

  /// The first page is being (re)loaded / the next one is being added.
  final bool loading;
  final bool loadingMore;
  final bool hasMore;

  /// Why the first page / the next page failed.
  final Object? error;
  final Object? moreError;
}

class LrPagesNotifier extends StateNotifier<LrPages> {
  /// [also] is added to the query for what an [LrFilter] cannot say, and
  /// [matches] is the same condition for a row written in this app.
  /// [keepRows]: a refresh reads again as many rows as were loaded, for a list
  /// whose rows can be ticked.
  LrPagesNotifier(
    this._repo,
    this._filter,
    this._sort, {
    Stream<LrChange>? changes,
    Map<String, dynamic> also = const {},
    bool Function(LorryReceipt lr)? matches,
    this.size = pageSize,
    this.keepRows = false,
  }) : _also = also,
       _matches = matches,
       super(const LrPages(loading: true)) {
    _changes = changes?.listen(_onChange);
    refresh();
  }

  static const pageSize = 50;

  /// The most rows the server sends at once. [size] has to divide it.
  static const maxPageSize = 200;
  final int size;
  final bool keepRows;

  /// Data younger than this is not fetched again on re-entry.
  static const _freshFor = Duration(seconds: 30);

  final LrRepository _repo;
  LrFilter _filter;
  ({LrSort by, bool ascending})? _sort;
  Map<String, dynamic> _also;
  bool Function(LorryReceipt lr)? _matches;
  StreamSubscription<LrChange>? _changes;

  /// Groups a burst of changes (a bulk payment) into one reload.
  final _reload = Debouncer(delay: const Duration(milliseconds: 500));

  /// Bumped by every first-page load: an answer to an older question (the
  /// search before the last keystroke) is dropped.
  int _gen = 0;
  int _nextPage = 1;
  DateTime? _lastOk;
  Future<void>? _pending;

  void setFilter(LrFilter filter) {
    _filter = filter;
    _load(sameQuery: false);
  }

  /// Another question altogether: filter and condition in one go.
  void ask(
    LrFilter filter, {
    Map<String, dynamic> also = const {},
    bool Function(LorryReceipt lr)? matches,
  }) {
    _filter = filter;
    _also = also;
    _matches = matches;
    _load(sameQuery: false);
  }

  Future<({List<LorryReceipt> rows, int total})> _read(int page, int limit) =>
      _repo.page(
        query: {...lrPageQuery(_filter, _sort), ..._also},
        page: page,
        limit: limit,
      );

  /// The first [want] rows, several large pages at a time.
  Future<({List<LorryReceipt> rows, int total})> _readFirst(int want) async {
    if (want <= size) return _read(1, size);
    final first = await _read(1, maxPageSize);
    final last = (min(want, first.total) / maxPageSize).ceil();
    final pages = [first.rows];
    for (var p = 2; p <= last; p += 4) {
      pages.addAll([
        for (final more in await Future.wait([
          for (var q = p; q < p + 4 && q <= last; q++) _read(q, maxPageSize),
        ]))
          more.rows,
      ]);
    }
    // A new LR meanwhile moves rows onto the next page: each only once.
    final seen = <String>{};
    return (
      rows: [
        for (final page in pages)
          for (final lr in page)
            if (seen.add(lr.id)) lr,
      ],
      total: first.total,
    );
  }

  /// Reads every row that matches, for "select all". Null when it failed (the
  /// state says why) or when the question changed meanwhile.
  Future<List<LorryReceipt>?> loadAll() async {
    if (state.loading || state.loadingMore) return null;
    if (!state.hasMore) return state.rows;
    final gen = _gen;
    _reload.cancel();
    LrPages now({bool busy = false, Object? failed}) => LrPages(
      rows: state.rows,
      total: state.total,
      hasMore: true,
      loadingMore: busy,
      error: state.error,
      moreError: failed,
    );
    state = now(busy: true);
    try {
      final all = await _readFirst(state.total);
      if (!mounted || gen != _gen) return null;
      _nextPage = (all.rows.length / size).ceil() + 1;
      state = LrPages(
        rows: all.rows,
        total: all.total,
        hasMore: all.rows.length < all.total,
      );
      return state.hasMore ? null : state.rows;
    } catch (e) {
      if (mounted && gen == _gen) state = now(failed: e);
      return null;
    }
  }

  void setSort(({LrSort by, bool ascending})? sort) {
    _sort = sort;
    _load(sameQuery: false);
  }

  /// Loads the first page again. Skipped while one is loading or the rows are
  /// fresh, unless [force].
  Future<void> refresh({bool force = false}) {
    final last = _lastOk;
    if (!force) {
      if (_pending != null) return _pending!;
      if (last != null && DateTime.now().difference(last) < _freshFor) {
        return Future.value();
      }
    }
    return _load(sameQuery: true);
  }

  Future<void> _load({required bool sameQuery}) {
    final gen = ++_gen;
    _reload.cancel();
    state = LrPages(
      rows: state.rows,
      total: state.total,
      hasMore: state.hasMore,
      loading: true,
      error: sameQuery ? state.error : null,
    );
    late final Future<void> run;
    run = _firstPage(gen, sameQuery: sameQuery).whenComplete(() {
      if (identical(_pending, run)) _pending = null;
    });
    return _pending = run;
  }

  Future<void> _firstPage(int gen, {required bool sameQuery}) async {
    try {
      final p = await _readFirst(
        keepRows && sameQuery ? state.rows.length : size,
      );
      if (!mounted || gen != _gen) return;
      _lastOk = DateTime.now();
      _nextPage = max(2, (p.rows.length / size).ceil() + 1);
      state = LrPages(
        rows: p.rows,
        total: p.total,
        hasMore: max(size, p.rows.length) < p.total,
      );
    } catch (e) {
      if (!mounted || gen != _gen) return;
      _lastOk = null;
      // Rows of the previous question are not an answer to this one. After a
      // failed refresh of the same question they stay, marked as old.
      state = sameQuery
          ? LrPages(
              rows: state.rows,
              total: state.total,
              hasMore: state.hasMore,
              error: e,
            )
          : LrPages(error: e);
    }
  }

  /// Adds the next page. After a failure it waits for [retry], so scrolling
  /// does not repeat a failing request.
  Future<void> loadMore({bool retry = false}) async {
    if (state.loading || state.loadingMore || !state.hasMore) return;
    if (state.moreError != null && !retry) return;
    final gen = _gen;
    final page = _nextPage;
    state = LrPages(
      rows: state.rows,
      total: state.total,
      hasMore: true,
      loadingMore: true,
      error: state.error,
    );
    try {
      final p = await _read(page, size);
      if (!mounted || gen != _gen) return;
      // An LR added on the server meanwhile moves rows onto the next page, so
      // some of them may be here already.
      final have = {for (final lr in state.rows) lr.id};
      // A delete during this request has already pointed _nextPage back.
      if (_nextPage == page) _nextPage = page + 1;
      state = LrPages(
        rows: [
          ...state.rows,
          for (final lr in p.rows)
            if (!have.contains(lr.id)) lr,
        ],
        total: p.total,
        hasMore: p.rows.isNotEmpty && (_nextPage - 1) * size < p.total,
        error: state.error,
      );
    } catch (e) {
      if (!mounted || gen != _gen) return;
      state = LrPages(
        rows: state.rows,
        total: state.total,
        hasMore: true,
        error: state.error,
        moreError: e,
      );
    }
  }

  /// A write made anywhere in the app.
  void _onChange(LrChange change) {
    if (!mounted) return;
    final lr = change.saved;
    final at = state.rows.indexWhere((r) => r.id == change.id);
    if (lr != null && (change.isNew || at < 0)) {
      // Only the server knows whether, and where, it belongs in this list.
      _reload(() {
        if (mounted) _load(sameQuery: true);
      });
      return;
    }
    if (at < 0) return;
    if (lr != null &&
        lrMatchesFilter(lr, _filter) &&
        (_matches?.call(lr) ?? true)) {
      _replaceRows([...state.rows]..[at] = lr, state.total);
      return;
    }
    // Deleted, or changed so it no longer matches: every later row moves up
    // one, so the page after the loaded rows is read again from there.
    final rows = [...state.rows]..removeAt(at);
    final next = rows.length ~/ size + 1;
    if (next < _nextPage) _nextPage = next;
    _replaceRows(rows, state.total > 0 ? state.total - 1 : 0);
  }

  void _replaceRows(List<LorryReceipt> rows, int total) => state = LrPages(
    rows: rows,
    total: total,
    hasMore: state.hasMore && rows.length < total,
    loading: state.loading,
    loadingMore: state.loadingMore,
    error: state.error,
    moreError: state.moreError,
  );

  @override
  void dispose() {
    _changes?.cancel();
    _reload.cancel();
    super.dispose();
  }
}

/// Does [lr] still pass the status / route / region / date / special filters?
/// The search text is left to the server, which searches more than a row shows.
bool lrMatchesFilter(LorryReceipt lr, LrFilter filter) {
  if (filter.status != null && lr.status != filter.status) return false;
  if (filter.route != null &&
      lr.route.toLowerCase() != filter.route!.toLowerCase()) {
    return false;
  }
  if (filter.region != null && lr.regionId != filter.region) return false;
  if (filter.specialOnly && !lr.isSpecialVehicle) return false;
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  final d = day(lr.date);
  final from = filter.fromDate;
  final to = filter.toDate;
  if (from != null && d.isBefore(day(from))) return false;
  if (to != null && d.isAfter(day(to))) return false;
  return true;
}

final lrPagesProvider = StateNotifierProvider<LrPagesNotifier, LrPages>((ref) {
  // Another user's rows must never stay on screen.
  ref.watch(currentUserProvider.select((u) => u?.id));
  final notifier = LrPagesNotifier(
    ref.watch(lrRepositoryProvider),
    ref.read(lrFilterProvider),
    ref.read(lrSortProvider),
    changes: ref.watch(lrChangesProvider).stream,
  );
  ref.listen(lrFilterProvider, (_, f) => notifier.setFilter(f));
  ref.listen(lrSortProvider, (_, s) => notifier.setSort(s));
  return notifier;
});

/// One column of the Warehouse screen: the LRs in [status], newest first.
final warehousePagesProvider =
    StateNotifierProvider.family<LrPagesNotifier, LrPages, LrStatus>((
      ref,
      status,
    ) {
      ref.watch(currentUserProvider.select((u) => u?.id));
      return LrPagesNotifier(
        ref.watch(lrRepositoryProvider),
        LrFilter(status: status),
        null,
        changes: ref.watch(lrChangesProvider).stream,
        size: 25,
      );
    });

/// The sums of the Reports screen and of Accounts & Billing. Read again after
/// any write.
final lrFiguresProvider = FutureProvider.autoDispose<LrFigures>((ref) {
  ref.watch(currentUserProvider.select((u) => u?.id));
  invalidateOnLrChange(ref);
  return ref.watch(lrRepositoryProvider).figures();
});
final paymentsSummaryProvider = FutureProvider.autoDispose<PaymentsSummary>((
  ref,
) {
  ref.watch(currentUserProvider.select((u) => u?.id));
  invalidateOnLrChange(ref);
  return ref.watch(lrRepositoryProvider).paymentsSummary();
});

/// The newest LRs with a special vehicle, and how many there are.
final specialLrsProvider =
    FutureProvider.autoDispose<({List<LorryReceipt> rows, int total})>((ref) {
      ref.watch(currentUserProvider.select((u) => u?.id));
      invalidateOnLrChange(ref);
      return ref
          .watch(lrRepositoryProvider)
          .page(query: const {'special': 'true'}, page: 1, limit: 10);
    });

/// Regions the user has LRs in, for the list's region filter.
final lrRegionsProvider =
    FutureProvider.autoDispose<List<({String id, String name})>>((ref) {
      ref.watch(currentUserProvider.select((u) => u?.id));
      return ref.watch(lrRepositoryProvider).regions();
    });

/// The newest LRs, for the dashboard. Read again after any write.
final recentLrsProvider = FutureProvider.autoDispose<List<LorryReceipt>>((
  ref,
) async {
  ref.watch(currentUserProvider.select((u) => u?.id));
  invalidateOnLrChange(ref);
  final page = await ref.watch(lrRepositoryProvider).page(page: 1, limit: 6);
  return page.rows;
});
