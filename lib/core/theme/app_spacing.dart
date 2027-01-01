import 'package:flutter/widgets.dart';

/// The app's 8-point grid. Every gap and padding is a multiple of 8; 4 is the
/// one half step, for things that belong together (an icon and its word).
abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;

  /// Space between the screen edge and the page content, and between cards:
  /// 16 on phones and tablets, 24 on desktop.
  static double pageOf(double width) => width < 1000 ? md : lg;

  static double page(BuildContext context) =>
      pageOf(MediaQuery.sizeOf(context).width);

  static EdgeInsets pageInsets(BuildContext context) =>
      EdgeInsets.all(page(context));
}

/// Corner radii, on the same grid.
abstract final class AppRadius {
  /// Icon chips, tags, small tiles.
  static const sm = 8.0;

  /// Buttons, fields, tiles inside a card.
  static const md = 16.0;

  /// Cards and dialogs.
  static const lg = 24.0;
}
