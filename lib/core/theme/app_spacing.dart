import 'package:flutter/widgets.dart';
import 'breakpoints.dart';

/// The app's one set of spacing values, so screens stop inventing their own.
/// Gaps come only from 4, 8, 12, 16 and 24.
abstract final class AppSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;

  /// Space between the screen edge and the page content: 8 on phones,
  /// 12 on tablets, 16 on desktop.
  static double pageOf(double width) {
    if (width < Breakpoints.phone) return sm;
    if (width < 1000) return md;
    return lg;
  }

  static double page(BuildContext context) =>
      pageOf(MediaQuery.sizeOf(context).width);

  static EdgeInsets pageInsets(BuildContext context) =>
      EdgeInsets.all(page(context));
}
