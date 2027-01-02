import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/providers/auth_provider.dart';

/// The time, for the age of a list. A test sets its own.
final masterClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// What the master lists of one signed-in user share.
class MasterChanges {
  MasterChanges({this.now = DateTime.now, this.signedIn = true});

  final DateTime Function() now;

  /// False after signing out: the server would refuse every list.
  final bool signedIn;

  /// Goes up with every change this app makes to a master. All lists read
  /// before the change are then out of date, not only the changed one: a
  /// vehicle row carries the names of its driver and transporter.
  int count = 0;
}

/// Watched by every master list, so signing in as somebody else starts them
/// empty: the next person may be of another region.
final masterChangesProvider = Provider<MasterChanges>((ref) {
  final user = ref.watch(currentUserProvider.select((u) => u?.id));
  return MasterChanges(
    now: ref.watch(masterClockProvider),
    signedIn: user != null,
  );
});

/// A master list, loaded whole and kept for a few minutes.
///
/// The state is empty until the first load is complete. A load that fails keeps
/// what was there and does not count: the next [refreshIfStale] tries again.
abstract class MasterListNotifier<T> extends StateNotifier<List<T>> {
  MasterListNotifier([MasterChanges? changes])
    : _changes = changes ?? MasterChanges(),
      super(const []) {
    if (_changes.signedIn) refreshIfStale();
  }

  static const _freshFor = Duration(minutes: 5);

  final MasterChanges _changes;

  /// When [state] was read, and how many changes there had been.
  DateTime? _readAt;
  int? _readChanges;

  /// The load on its way, shared by everyone who opens a screen meanwhile.
  Future<void>? _pending;

  /// Whether the rows have come at all: an empty list may also be one that is
  /// still on its way, or that failed.
  bool _loaded = false;

  /// Waits for the first load, or tries again if it failed. False when the rows
  /// could not be had. Does not ask the server when they are there already.
  Future<bool> ready() async {
    if (!_loaded) await refreshIfStale();
    return _loaded;
  }

  /// Counts [refresh], so an older load knows that it was overtaken.
  int _asked = 0;

  /// Every row, from the server.
  Future<List<T>> fetch();

  /// Loads the list, unless it was read in the last five minutes and no master
  /// has changed since. For opening a screen.
  Future<void> refreshIfStale() {
    final at = _readAt;
    final fresh =
        at != null &&
        _readChanges == _changes.count &&
        _changes.now().difference(at) < _freshFor;
    return fresh ? Future.value() : _pending ?? _start();
  }

  /// Loads the list as it is now: after a save, or when the user asks.
  Future<void> refresh() {
    _asked++;
    _readAt = null;
    return _start();
  }

  Future<void> _start() {
    late final Future<void> load;
    load = _load().whenComplete(() {
      if (identical(_pending, load)) _pending = null;
    });
    return _pending = load;
  }

  Future<void> _load() async {
    final asked = _asked;
    try {
      while (true) {
        final changes = _changes.count;
        final rows = await fetch();
        if (!mounted) return;
        if (asked != _asked) return await _pending;
        // Something was saved while the pages came in: they may lack it.
        if (changes != _changes.count) continue;
        state = rows;
        _loaded = true;
        _readAt = _changes.now();
        _readChanges = changes;
        return;
      }
    } catch (_) {
      // A transient backend/DB error shouldn't crash the UI; keep prior state.
    }
  }

  /// Runs [write] and has every master list read again when it is next opened,
  /// also after an error: the server may have saved it all the same.
  Future<R> change<R>(Future<R> Function() write) async {
    try {
      return await write();
    } finally {
      _changes.count++;
    }
  }

  /// Puts a saved change on screen without waiting for the next load.
  void show(List<T> Function(List<T> rows) next) {
    if (mounted) state = next(state);
  }
}
