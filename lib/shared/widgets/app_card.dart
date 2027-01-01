import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/theme/glass.dart';

/// A card's title row. First in an [AppCard]'s column, it stays on the glass
/// and everything after it goes on the white panel.
abstract interface class CardHeading implements Widget {}

/// A glass pane holding one group of related things, in two layers: a frosted
/// pane outside and a white panel inside, so text and figures stay sharp.
///
/// The panel holds everything below the card's [CardHeading]. A card without
/// one is a single pane, unless [panel] asks for the inner layer.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color? color;
  final double radius;
  final bool panel;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.color,
    this.radius = AppRadius.lg,
    this.panel = false,
  });

  /// The glass left showing around the panel. It comes out of [padding], so
  /// the second layer costs the content no width.
  static const _rim = AppSpacing.sm;

  @override
  Widget build(BuildContext context) {
    final content = child;
    final titled =
        content is Column &&
        content.children.isNotEmpty &&
        content.children.first is CardHeading;
    final layered = color == null && (titled || panel);
    return GlassShadow(
      radius: radius,
      child: Container(
        decoration: Glass.pane(
          radius: radius,
          color: color ?? (layered ? Glass.frost : Glass.card),
        ),
        padding: layered ? const EdgeInsets.all(_rim) : padding,
        child: !layered
            ? child
            : titled
            ? _titled(content)
            : _panel(child),
      ),
    );
  }

  Widget _panel(Widget child) => Container(
    padding: EdgeInsets.fromLTRB(
      (padding.left - _rim).clamp(0, double.infinity),
      (padding.top - _rim).clamp(0, double.infinity),
      (padding.right - _rim).clamp(0, double.infinity),
      (padding.bottom - _rim).clamp(0, double.infinity),
    ),
    decoration: Glass.panel,
    child: child,
  );

  Widget _titled(Column column) {
    final rest = column.children.sublist(1);
    // A list that fills the card's height needs the panel to fill it too.
    final fills = rest.any((w) => w is Flexible);
    final body = _panel(
      Column(
        mainAxisAlignment: column.mainAxisAlignment,
        mainAxisSize: column.mainAxisSize,
        crossAxisAlignment: column.crossAxisAlignment,
        children: rest,
      ),
    );
    return Column(
      mainAxisSize: fills ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The heading brings its own space below.
        Padding(
          padding: EdgeInsets.fromLTRB(
            (padding.left - _rim).clamp(0, double.infinity),
            _rim,
            (padding.right - _rim).clamp(0, double.infinity),
            0,
          ),
          child: column.children.first,
        ),
        if (rest.isNotEmpty) fills ? Expanded(child: body) : body,
      ],
    );
  }
}
