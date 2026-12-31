import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/debouncer.dart';
import '../../../shared/models/lr_models.dart';
import '../../auth/providers/auth_provider.dart';
import '../data/lr_repository.dart';
import 'lr_providers.dart';

// The LR list, one page at a time (23 Dec 2026). The server searches, filters
// and sorts; the app holds only the rows scrolled to so far. Screens that still
// need every LR (Accounts, Reports, Warehouse) use lrListProvider.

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
  LrPagesNotifier(
    this._repo,
    this._filter,
    this._sort, {
    Stream<LrChange>? changes,
  }) : super(const LrPages(loading: true)) {
    _changes = changes?.listen(_onChange);
    refresh();
  }

  static const pageSize = 50;

  /// Data younger than this is not fetched again on re-entry.
  static const _freshFor = Duration(seconds: 30);

  final LrRepository _repo;
  LrFilter _filter;
  ({LrSort by, bool ascending})? _sort;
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
      final p = await _repo.page(
        query: lrPageQuery(_filter, _sort),
        page: 1,
        limit: pageSize,
      );
      if (!mounted || gen != _gen) return;
      _lastOk = DateTime.now();
      _nextPage = 2;
      state = LrPages(
        rows: p.rows,
        total: p.total,
        hasMore: pageSize < p.total,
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
      final p = await _repo.page(
        query: lrPageQuery(_filter, _sort),
        page: page,
        limit: pageSize,
      );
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
        hasMore: p.rows.isNotEmpty && (_nextPage - 1) * pageSize < p.total,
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
    if (lr != null && lrMatchesFilter(lr, _filter)) {
      _replaceRows([...state.rows]..[at] = lr, state.total);
      return;
    }
    // Deleted, or changed so it no longer matches: every later row moves up
    // one, so the page after the loaded rows is read again from there.
    final rows = [...state.rows]..removeAt(at);
    final next = rows.length ~/ pageSize + 1;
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
