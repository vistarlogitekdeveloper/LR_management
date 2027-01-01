import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_spacing.dart';

/// The layered glass look: panes of light over the [AmbientBackground].
///
/// A pane is a see-through white with a bright rim and a soft plum shadow. It
/// does not blur: the light behind it is already soft, so a blur would cost
/// time on every frame and change nothing. Only what floats over real content
/// (dialogs) blurs, in [showAppDialog].
abstract final class Glass {
  /// Level 1: the menu and the page bar.
  static const bar = Color(0x8FFFFFFF);

  /// Level 2: cards. Solid enough for text and tables to read clearly.
  static const card = Color(0xA6FFFFFF);

  /// A card's outer pane when a white [panel] holds its content.
  /// Tinted plum, like the LR number strip on the Create LR page.
  static const frost = Color(0x0F7A1F6E);

  /// The edge of a [frost] pane.
  static const frostLine = Color(0x2E7A1F6E);

  /// The panel inside a card: milky glass, so the plum shows through and the
  /// white does not glare. No shadow, which would show through as grey.
  static final panel = BoxDecoration(
    color: const Color(0x8CFFFFFF),
    borderRadius: BorderRadius.circular(AppRadius.md),
    border: Border.all(color: const Color(0x80FFFFFF)),
  );

  /// Level 3: tiles and fields on a card.
  static const tile = Color(0xB3FFFFFF);

  /// Level 4: dialogs and menus over content.
  static const sheet = Color(0xF5FFFFFF);

  /// The lit edge of a pane.
  static const rim = Color(0xE6FFFFFF);

  /// A line on glass: dividers and the edge of tiles and fields.
  static const line = Color(0x1F7A1F6E);

  static const cardShadow = [
    BoxShadow(color: Color(0x0F5E1654), offset: Offset(0, 8), blurRadius: 24),
    BoxShadow(color: Color(0x0A241726), offset: Offset(0, 1), blurRadius: 2),
  ];

  static const sheetShadow = [
    BoxShadow(color: Color(0x335E1654), offset: Offset(0, 24), blurRadius: 64),
  ];

  /// A card pane. The shadow is drawn outside the pane only, or it would
  /// show through the glass and make it grey.
  static BoxDecoration pane({
    double radius = AppRadius.lg,
    Color color = card,
  }) => BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(radius),
    border: color == frost
        ? Border.all(color: frostLine)
        : Border.all(color: rim, width: 1.5),
  );

  /// A small pane that carries a meaning in its colour, such as a dashboard
  /// tile: [tint] over milky glass, pale enough for grey labels to read.
  static BoxDecoration tinted(Color tint, {double radius = AppRadius.md}) =>
      BoxDecoration(
        color: Color.alphaBlend(
          tint.withValues(alpha: 0.13),
          const Color(0x80FFFFFF),
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: tint.withValues(alpha: 0.4)),
      );
}

/// Paints [shadows] around a rounded box but not under it.
class GlassShadow extends StatelessWidget {
  final Widget child;
  final double radius;
  final List<BoxShadow> shadows;

  const GlassShadow({
    super.key,
    required this.child,
    this.radius = AppRadius.lg,
    this.shadows = Glass.cardShadow,
  });

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _OuterShadowPainter(radius, shadows), child: child);
}

class _OuterShadowPainter extends CustomPainter {
  final double radius;
  final List<BoxShadow> shadows;
  const _OuterShadowPainter(this.radius, this.shadows);

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(160))
        ..addRRect(box),
    );
    for (final s in shadows) {
      canvas.drawRRect(
        box.shift(s.offset).inflate(s.spreadRadius),
        s.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter old) =>
      old.radius != radius || old.shadows != shadows;
}

/// The light behind the glass: a pale base with four soft glows in the logo's
/// colours. Still, and painted once, so it costs nothing while scrolling.
class AmbientBackground extends StatelessWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      const RepaintBoundary(child: CustomPaint(painter: _AmbientPainter())),
      child,
    ],
  );
}

class _AmbientPainter extends CustomPainter {
  const _AmbientPainter();

  /// Centre (as a fraction of the screen), radius (of the longer side), colour.
  static const _glows = [
    (Offset(0.02, 0.05), 0.55, Color(0x3D9C3A90)),
    (Offset(0.95, 0.00), 0.50, Color(0x33F5821F)),
    (Offset(0.85, 0.95), 0.60, Color(0x337A1F6E)),
    (Offset(0.25, 1.05), 0.50, Color(0x26FFB422)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = AppColors.mist);
    for (final (at, r, color) in _glows) {
      final centre = Offset(at.dx * size.width, at.dy * size.height);
      final radius = r * size.longestSide;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_AmbientPainter oldDelegate) => false;
}

/// [showDialog] with the page behind it blurred, as if seen through glass.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  useRootNavigator: useRootNavigator,
  builder: (context) => Stack(
    fit: StackFit.expand,
    children: [
      // Below the dialog and blind to taps, so a tap outside still closes it.
      Positioned.fill(
        child: IgnorePointer(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: const SizedBox.expand(),
          ),
        ),
      ),
      builder(context),
    ],
  ),
);
