/// The screen widths the layout changes at, shared by every screen so the
/// app switches between phone, tablet and desktop at the same points.
abstract final class Breakpoints {
  /// Below this: a phone (bottom bar, one column, bigger tap targets).
  static const double phone = 600;

  /// From this up: a wide screen (the menu stays open as a sidebar).
  static const double wide = 1100;
}
