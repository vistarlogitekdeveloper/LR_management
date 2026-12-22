import 'dart:async';

/// Runs an action only after calls have stopped for [delay], so typing
/// "MH12AB" into a search box filters once, not six times.
class Debouncer {
  Debouncer({this.delay = const Duration(milliseconds: 300)});

  final Duration delay;
  Timer? _timer;

  void call(void Function() action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  void cancel() => _timer?.cancel();
}
