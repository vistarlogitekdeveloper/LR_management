import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Sideways scroll for a [DataTable] that also makes the table at least as
/// wide as its card. On a wide screen the table then fills the card instead
/// of stopping where its text ends; on a narrow one it still scrolls.
///
/// Give the long text columns `columnWidth: const IntrinsicColumnWidth(flex: 1)`
/// ([flexColumn]) so they, not the gaps, take the extra width.
class TableScroll extends StatelessWidget {
  const TableScroll({
    super.key,
    required this.child,
    this.controller,
    this.padding,
  });

  final Widget child;
  final ScrollController? controller;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final inner = c.maxWidth - (padding?.horizontal ?? 0);
        return SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: padding,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: c.maxWidth.isFinite ? math.max(0, inner) : 0,
            ),
            child: child,
          ),
        );
      },
    );
  }
}

/// Column width for a long text column that should soak up spare width.
const flexColumn = IntrinsicColumnWidth(flex: 1);
