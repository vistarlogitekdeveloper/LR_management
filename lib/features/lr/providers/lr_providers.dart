import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/network/api_providers.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/models/user.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lookups/providers/lookups_provider.dart';
import '../data/lr_repository.dart';

class LrFilter {
  final String query;
  final LrStatus? status;
  final String? route;
  final String? region; // region_id; null = all regions
  final DateTime? fromDate; // inclusive lower bound (date-only); null = no min
  final DateTime? toDate; // inclusive upper bound (date-only); null = no max
  final bool specialOnly; // special vehicles only (migration 254)

  const LrFilter({
    this.query = '',
    this.status,
    this.route,
    this.region,
    this.fromDate,
    this.toDate,
    this.specialOnly = false,
  });

  /// True when any filter or search narrows the list.
  bool get isActive =>
      query.isNotEmpty ||
      status != null ||
      route != null ||
      region != null ||
      fromDate != null ||
      toDate != null ||
      specialOnly;

  LrFilter copyWith({
    String? query,
    LrStatus? status,
    String? route,
    String? region,
    DateTime? fromDate,
    DateTime? toDate,
    bool? specialOnly,
    bool clearStatus = false,
    bool clearRoute = false,
    bool clearRegion = false,
    bool clearDates = false,
  }) {
    return LrFilter(
      query: query ?? this.query,
      status: clearStatus ? null : (status ?? this.status),
      route: clearRoute ? null : (route ?? this.route),
      region: clearRegion ? null : (region ?? this.region),
      fromDate: clearDates ? null : (fromDate ?? this.fromDate),
      toDate: clearDates ? null : (toDate ?? this.toDate),
      specialOnly: specialOnly ?? this.specialOnly,
    );
  }
}

final lrRepositoryProvider = Provider<LrRepository>((ref) {
  final lookups = ref.watch(lookupsProvider).valueOrNull ?? const {};
  return LrRepository(ref.watch(apiClientProvider), lookups);
});

class LrNotifier extends StateNotifier<List<LorryReceipt>> {
  LrNotifier(this._repo, this._user) : super(const []) {
    refresh();
  }
  final LrRepository _repo;
  final AppUser? _user;

  /// Bumped on each refresh so a superseded load (e.g. the constructor's initial
  /// fetch and RefreshGate's on-entry fetch racing on first mount, or a fast
  /// re-navigation) stops writing state — only the latest refresh paints. Without
  /// this, two concurrent progressive loads could interleave their per-page
  /// writes and make the list visibly jump.
  int _refreshGen = 0;

  /// Timestamp of the last successful load. Used to skip a re-fetch when the
  /// user re-navigates to a screen whose data is still fresh — see [_freshFor].
  DateTime? _lastOk;

  /// A refresh already in flight — subsequent callers await the same future
  /// instead of triggering a duplicate walk of /lrs. Cleared when the fetch
  /// settles (whenComplete), so a later call starts a fresh one.
  Future<void>? _pending;

  /// The failure from the most recent load, cleared on the next success.
  ///
  /// [refresh] deliberately never throws — the screens that render this state
  /// keep their previous rows through a transient backend blip rather than
  /// blanking. That leaves a caller with nothing cached to fall back on (the
  /// tracking History tab, which derives entirely from this list) unable to
  /// tell an empty result from a failed one, so it reads this instead.
  Object? get lastError => _lastError;
  Object? _lastError;

  /// Data younger than this is served from cache; a re-entry within the window
  /// is a no-op. Kept short so anything the user just changed elsewhere
  /// (create / edit / status change) still surfaces on a fresh nav within
  /// seconds. Explicit refresh (pull-to-refresh, force=true) bypasses this.
  static const _freshFor = Duration(seconds: 30);

  /// Operators may only see the LRs they created — region scope alone still
  /// exposes peers' consignments. Admins / super admins / accounts see the full
  /// (backend-scoped) set.
  ///
  /// NOTE: this is a UI-side filter. For true enforcement the backend must also
  /// scope GET /lrs and GET /lrs/:id by created_by for operators.
  List<LorryReceipt> _scoped(List<LorryReceipt> all) {
    final u = _user;
    if (u != null && u.isOperator) {
      return all.where((lr) => lr.enteredBy == u.id).toList();
    }
    return all;
  }

  /// Fetches the LR list, applying two short-circuits:
  ///   * TTL (`_freshFor`): a re-nav within the window returns immediately;
  ///     the screen renders from the cached state without another API hit.
  ///   * In-flight dedupe (`_pending`): if a fetch is already running (e.g.
  ///     the notifier constructor kicked one off and RefreshGate then tried
  ///     to as well), the second caller awaits the same future.
  /// Callers that need bypass (pull-to-refresh, after a mutation elsewhere)
  /// pass `force: true`.
  Future<void> refresh({bool force = false}) {
    if (!force &&
        state.isNotEmpty &&
        _lastOk != null &&
        DateTime.now().difference(_lastOk!) < _freshFor) {
      return Future.value();
    }
    return _pending ??= _doRefresh().whenComplete(() => _pending = null);
  }

  Future<void> _doRefresh() async {
    try {
      // Render progressively: each page repaints the list as it arrives, so the
      // first ~100 LRs show almost immediately instead of waiting for the whole
      // set. The shimmer (gated on an empty list) clears as soon as page 1
      // lands. `mounted` guards against a state write after disposal.
      final gen = ++_refreshGen;
      // Only paint progressively on a COLD list (first load / empty). When the
      // list is already populated (a re-open / pull-to-refresh), we already show
      // data, so streaming per-page gives nothing — and, crucially, replacing
      // the full list with a partial first page would truncate it if a later
      // page then failed. So on a warm list we accumulate silently and commit
      // the full set once, keeping the prior list intact on any mid-stream error.
      final paintProgressively = state.isEmpty;
      final acc = <LorryReceipt>[];
      final all = await _repo.list(
        onPage: (page) {
          // Stop if disposed or superseded by a newer refresh.
          if (!mounted || gen != _refreshGen) return;
          acc.addAll(page);
          if (paintProgressively) state = _scoped(List.of(acc));
        },
      );
      // Authoritative final state — also clears stale rows on an empty result,
      // where no non-empty page callback replaced them.
      if (mounted && gen == _refreshGen) {
        state = _scoped(all);
        _lastOk = DateTime.now();
        _lastError = null;
      }
    } catch (e) {
      // A transient backend/DB error shouldn't crash the UI; keep prior state.
      // Recorded on [lastError] so a caller with nothing cached to fall back on
      // can surface it instead of rendering a misleading empty state.
      _lastError = e;
    }
  }

  Future<LorryReceipt> create(
    Map<String, dynamic> payload, {
    EwbInput? ewb,
    String? idempotencyKey,
  }) async {
    final created = await _repo.create(
      payload,
      ewb: ewb,
      idempotencyKey: idempotencyKey,
    );
    state = [created, ...state];
    return created;
  }

  /// Runs a write that carries an `If-Match: <version>` header. On a 412
  /// VERSION_CONFLICT (the DB moved past the version we sent — e.g. another
  /// tab/user/backend trigger bumped it between our last list fetch and this
  /// click), silently refetch the specific LR so the UI reflects the current
  /// server state, then rethrow. The caller shows a friendly "please try
  /// again" message; the user's next click carries the fresh version and
  /// succeeds.
  ///
  /// We deliberately don't auto-retry the write: payment endpoints trigger
  /// notification emails and record timestamps, so re-firing without an
  /// explicit user confirmation risks double-notifications on an already-
  /// completed action.
  Future<LorryReceipt> _versionSafeWrite(
    String id,
    Future<LorryReceipt> Function() write,
  ) async {
    try {
      return await write();
    } catch (e) {
      // Caught as Object, then unwrapped — NOT `on ApiException`. The network
      // interceptor maps a backend error by PARKING an ApiException on
      // DioException.error (api_client._withMappedError does
      // `e.copyWith(error: ApiException(...))`), so what actually propagates out
      // of dio is a DioException. An `on ApiException` clause therefore never
      // matched, and this whole recovery was dead code: the 412 refetch never
      // ran, so the cached list kept the stale version and the next write from
      // it conflicted again.
      final api = asApiException(e);
      if (api != null && api.isVersionConflict) {
        await _refetchOne(id);
      }
      rethrow;
    }
  }

  /// Reload a single LR from the server and replace it in local state — used
  /// after a version conflict so the next click carries the current version.
  /// Best-effort: if the refetch itself fails (network drop, 5xx), we keep
  /// the stale row and let the caller surface the original conflict.
  Future<void> _refetchOne(String id) async {
    try {
      final fresh = await _repo.getById(id);
      if (!mounted) return;
      state = [for (final lr in state) lr.id == id ? fresh : lr];
    } catch (_) {}
  }

  Future<LorryReceipt> updateLr(
    String id,
    int version,
    Map<String, dynamic> payload, {
    EwbInput? ewb,
    String? existingEwbId,
    int existingEwbVersion = 0,
  }) => _versionSafeWrite(id, () async {
    final updated = await _repo.update(
      id,
      version,
      payload,
      ewb: ewb,
      existingEwbId: existingEwbId,
      existingEwbVersion: existingEwbVersion,
    );
    state = [for (final lr in state) lr.id == updated.id ? updated : lr];
    return updated;
  });

  /// Marks the 90% transporter advance as paid (backend computes the amount and
  /// triggers the notification email), then refreshes the LR in local state.
  Future<LorryReceipt> markAdvancePaid(String id, int version) =>
      _versionSafeWrite(id, () async {
        final updated = await _repo.markAdvancePaid(id, version);
        state = [for (final lr in state) lr.id == updated.id ? updated : lr];
        return updated;
      });

  /// Completes the payment (releases the POD balance; backend settles the amount
  /// and triggers the notification email), then refreshes the LR in local state.
  Future<LorryReceipt> completePayment(String id, int version) =>
      _versionSafeWrite(id, () async {
        final updated = await _repo.completePayment(id, version);
        state = [for (final lr in state) lr.id == updated.id ? updated : lr];
        return updated;
      });

  /// Sends the LR to Accounts for payment (backend flips the flag + emails
  /// Accounts), then refreshes the LR in local state.
  Future<LorryReceipt> sendForPayment(String id, int version) =>
      _versionSafeWrite(id, () async {
        final updated = await _repo.sendForPayment(id, version);
        state = [for (final lr in state) lr.id == updated.id ? updated : lr];
        return updated;
      });

  /// Requests the balance with the POD (or replaces the POD), then refreshes
  /// the LR in local state so both the LR list and Accounts see the request.
  Future<LorryReceipt> requestBalance(
    String id,
    int version, {
    required String fileName,
    List<int>? bytes,
    String? filePath,
    Map<String, String> charges = const {},
  }) => _versionSafeWrite(id, () async {
    final updated = await _repo.requestBalance(
      id,
      version,
      fileName: fileName,
      bytes: bytes,
      filePath: filePath,
      charges: charges,
    );
    // The POD can move the LR to Delivered on the server, and the reply is the
    // bare row (no status association — it would read as Booked), so cache a
    // full re-read. Falls back to the reply if that re-read fails.
    LorryReceipt fresh;
    try {
      fresh = await _repo.getById(updated.id);
    } catch (_) {
      fresh = updated;
    }
    state = [for (final lr in state) lr.id == fresh.id ? fresh : lr];
    return fresh;
  });

  Future<void> changeStatus(String id, LrStatus to, {String? reason}) async {
    await _repo.changeStatus(id, to.code, reason: reason);
    final fresh = await _repo.getById(id);
    state = [for (final lr in state) lr.id == id ? fresh : lr];
  }

  Future<void> remove(String id) async {
    await _repo.remove(id);
    state = state.where((lr) => lr.id != id).toList();
  }

  LorryReceipt? findById(String id) {
    for (final lr in state) {
      if (lr.id == id) return lr;
    }
    return null;
  }
}

final lrListProvider = StateNotifierProvider<LrNotifier, List<LorryReceipt>>((
  ref,
) {
  return LrNotifier(
    ref.watch(lrRepositoryProvider),
    ref.watch(currentUserProvider),
  );
});

/// First-load flag for the LR list: `true` until the initial GET /lrs settles
/// (cleared by the route's RefreshGate). The list screen shows a shimmer while
/// this is true AND the list is still empty, so a pending fetch no longer looks
/// like an empty result.
final lrListLoadingProvider = StateProvider<bool>((ref) => true);

/// Why the last LR list load failed, or null after a good load. The list
/// screen shows it with a Retry button, so a failed load never looks like
/// "No LRs found".
final lrListErrorProvider = StateProvider<Object?>((ref) => null);

/// Loads the LR list and records the outcome on [lrListErrorProvider].
/// [force] skips the 30-second cache (the Retry button).
Future<void> loadLrList(WidgetRef ref, {bool force = false}) async {
  final notifier = ref.read(lrListProvider.notifier);
  await notifier.refresh(force: force);
  ref.read(lrListErrorProvider.notifier).state = notifier.lastError;
}

final lrFilterProvider = StateProvider<LrFilter>((ref) => const LrFilter());

final filteredLrsProvider = Provider<List<LorryReceipt>>((ref) {
  final list = ref.watch(lrListProvider);
  final filter = ref.watch(lrFilterProvider);
  return list.where((lr) {
    if (filter.status != null && lr.status != filter.status) return false;
    if (filter.route != null && lr.route != filter.route) return false;
    if (filter.region != null && lr.regionId != filter.region) return false;
    if (filter.specialOnly && !lr.isSpecialVehicle) return false;
    if (filter.fromDate != null || filter.toDate != null) {
      // Compare by calendar day so both endpoints are inclusive regardless of
      // any time component on lr.date / the picked bounds.
      final d = DateTime(lr.date.year, lr.date.month, lr.date.day);
      final from = filter.fromDate;
      final to = filter.toDate;
      if (from != null &&
          d.isBefore(DateTime(from.year, from.month, from.day))) {
        return false;
      }
      if (to != null && d.isAfter(DateTime(to.year, to.month, to.day))) {
        return false;
      }
    }
    if (filter.query.isNotEmpty) {
      final q = filter.query.toLowerCase();
      final hay = [
        lr.number,
        lr.consignor.name,
        lr.consignee.name,
        lr.vehicle.number,
        lr.route,
        lr.ewb?.number ?? '',
      ].join(' ').toLowerCase();
      if (!hay.contains(q)) return false;
    }
    return true;
  }).toList();
});

/// Quick summary lookup from the already-loaded list.
final lrByIdProvider = Provider.family<LorryReceipt?, String>((ref, id) {
  final list = ref.watch(lrListProvider);
  for (final lr in list) {
    if (lr.id == id) return lr;
  }
  return null;
});

/// Full LR detail (invoice items, attachments, freight, EWB) fetched on demand.
final lrDetailProvider = FutureProvider.autoDispose
    .family<LorryReceipt, String>((ref, id) async {
      return ref.watch(lrRepositoryProvider).getById(id);
    });

/// Backend-authoritative preview of the next LR number (used by the Create LR
/// banner). Fetches from GET /lrs/next-number instead of guessing from the
/// loaded LR list — the local guess drifts after a DB migration.
final nextLrNumberProvider = FutureProvider.autoDispose<String>((ref) async {
  return ref.watch(lrRepositoryProvider).nextNumber();
});
