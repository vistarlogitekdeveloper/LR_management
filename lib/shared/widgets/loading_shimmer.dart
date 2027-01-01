import 'package:flutter/material.dart';

import '../../core/theme/app_spacing.dart';
import '../../core/theme/glass.dart';
import 'app_card.dart';

/// A lightweight shimmer placeholder shown while a screen's first data load is
/// in flight, so an empty API response and a still-loading one no longer look
/// identical.
///
/// Self-contained — no package dependency. A single repeating controller drives
/// a light band that a [ShaderMask] sweeps across the grey placeholder shapes in
/// the subtree, so every [ShimmerBox] under one [Shimmer] animates in unison.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});

  final Widget child;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  // Base (the resting placeholder colour) and the brighter sweep highlight:
  // plum-tinted, to sit quietly on the glass.
  static const _base = Color(0xFFE0D0DF);
  static const _highlight = Color(0xFFF3EAF3);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Still shapes when the device asks for reduced motion.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = _controller.value; // 0 → 1
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            // A moving highlight band. Stops are clamped to [0,1] and stay
            // non-decreasing because the base offsets are ordered.
            return LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: const [_base, _highlight, _base],
              stops: [
                (t - 0.3).clamp(0.0, 1.0),
                t.clamp(0.0, 1.0),
                (t + 0.3).clamp(0.0, 1.0),
              ],
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// One grey placeholder block. Only meaningful inside a [Shimmer] ancestor,
/// which recolours it with the animated sweep.
class ShimmerBox extends StatelessWidget {
  const ShimmerBox({super.key, this.width, this.height = 14, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        // Recoloured by the Shimmer ShaderMask; this is only the fallback tint.
        color: _ShimmerState._base,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// A block of shimmer rows approximating a loading table or list. Drop this in
/// wherever a list screen would otherwise show its "no records" text during the
/// initial fetch.
class ShimmerRows extends StatelessWidget {
  const ShimmerRows({
    super.key,
    this.rows = 8,
    this.showLeadingIcon = true,
    this.animate = true,
  });

  final int rows;

  /// Renders a small leading square (matching tables that lead with an action
  /// or icon column).
  final bool showLeadingIcon;

  /// Off inside another [Shimmer], which already animates it.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final shapes = Column(
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                if (showLeadingIcon) ...[
                  const ShimmerBox(width: 34, height: 20, radius: 6),
                  const SizedBox(width: 16),
                ],
                const Expanded(flex: 3, child: ShimmerBox()),
                const SizedBox(width: 16),
                const Expanded(flex: 2, child: ShimmerBox()),
                const SizedBox(width: 16),
                const Expanded(flex: 2, child: ShimmerBox()),
                const SizedBox(width: 16),
                const Expanded(flex: 1, child: ShimmerBox()),
              ],
            ),
          ),
      ],
    );
    return animate ? Shimmer(child: shapes) : shapes;
  }
}

/// A block of shimmer cards for card-style/mobile lists and dashboards.
class ShimmerCards extends StatelessWidget {
  const ShimmerCards({super.key, this.cards = 4, this.height = 76});

  final int cards;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < cards; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            height: height,
            decoration: BoxDecoration(
              color: Glass.tile,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: Glass.line),
            ),
            // Inside the card: the sweep recolours all it covers, and the
            // card itself should stay glass.
            child: const Shimmer(
              child: Row(
                children: [
                  ShimmerBox(width: 32, height: 32, radius: 8),
                  SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _Bar(0.4),
                        SizedBox(height: 8),
                        _Bar(0.65, height: 12),
                      ],
                    ),
                  ),
                  SizedBox(width: 16),
                  ShimmerBox(width: 64, height: 16, radius: 8),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A placeholder line taking [part] of the width it is given.
class _Bar extends StatelessWidget {
  const _Bar(this.part, {this.height = 14});

  final double part;
  final double height;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: part,
    alignment: Alignment.centerLeft,
    child: ShimmerBox(height: height),
  );
}

/// The title row of a card that is loading.
class _HeadingSkeleton extends StatelessWidget implements CardHeading {
  const _HeadingSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.only(bottom: 8),
    child: Shimmer(
      child: Row(
        children: [
          ShimmerBox(width: 32, height: 32, radius: 8),
          SizedBox(width: 8),
          ShimmerBox(width: 136, height: 18),
        ],
      ),
    ),
  );
}

/// A titled card that is loading: [rows] of label-and-value pairs, or of form
/// fields when [fields] is set.
class CardSkeleton extends StatelessWidget {
  const CardSkeleton({
    super.key,
    this.rows = 3,
    this.columns = 2,
    this.fields = false,
  });

  final int rows;
  final int columns;
  final bool fields;

  @override
  Widget build(BuildContext context) => AppCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _HeadingSkeleton(),
        Shimmer(
          child: LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth < 480 ? 1 : columns;
              return Column(
                children: [
                  for (var r = 0; r < rows; r++) ...[
                    if (r > 0) const SizedBox(height: 16),
                    Row(
                      children: [
                        for (var i = 0; i < cols; i++) ...[
                          if (i > 0) const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const _Bar(0.3, height: 12),
                                const SizedBox(height: 8),
                                fields
                                    ? const ShimmerBox(height: 48, radius: 16)
                                    : const _Bar(0.7),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

/// What a [PageSkeleton] stands in for.
enum SkeletonShape { list, form, detail, document }

/// A page that is loading: placeholders in the rough shape of what is coming,
/// instead of a spinner on a blank page.
class PageSkeleton extends StatelessWidget {
  const PageSkeleton({
    super.key,
    this.shape = SkeletonShape.list,
    this.cards = 4,
    this.height = 120,
  });

  final SkeletonShape shape;

  /// How many, and how tall, for a [SkeletonShape.list].
  final int cards;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      padding: AppSpacing.pageInsets(context),
      child: switch (shape) {
        SkeletonShape.list => ShimmerCards(cards: cards, height: height),
        SkeletonShape.form => const _Stack([
          CardSkeleton(rows: 1, columns: 3, fields: true),
          CardSkeleton(rows: 2, fields: true),
          CardSkeleton(rows: 2, columns: 3, fields: true),
        ]),
        SkeletonShape.detail => LayoutBuilder(
          builder: (context, c) {
            const main = _Stack([
              CardSkeleton(),
              CardSkeleton(rows: 2),
              CardSkeleton(),
            ]);
            const side = _Stack([
              CardSkeleton(columns: 1),
              CardSkeleton(rows: 5, columns: 1),
            ]);
            if (c.maxWidth < 900) return const _Stack([main, side]);
            return const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: main),
                SizedBox(width: 24),
                Expanded(flex: 2, child: side),
              ],
            );
          },
        ),
        SkeletonShape.document => const _DocumentSkeleton(),
      },
    );
  }
}

/// Cards one under another, a card's gap apart.
class _Stack extends StatelessWidget {
  const _Stack(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (i, child) in children.indexed) ...[
        if (i > 0) const SizedBox(height: 24),
        child,
      ],
    ],
  );
}

/// A printed sheet that is being prepared: logo, title, then ruled rows.
class _DocumentSkeleton extends StatelessWidget {
  const _DocumentSkeleton();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    color: Colors.white,
    child: const Shimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ShimmerBox(width: 96, height: 56, radius: 8),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Bar(0.5, height: 18),
                    SizedBox(height: 8),
                    _Bar(0.8, height: 12),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 24),
          ShimmerRows(rows: 6, showLeadingIcon: false, animate: false),
          SizedBox(height: 16),
          ShimmerBox(height: 160, radius: 8),
          SizedBox(height: 16),
          ShimmerRows(rows: 3, showLeadingIcon: false, animate: false),
        ],
      ),
    ),
  );
}

/// The dashboard while its figures load: number tiles, then two cards.
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key, this.tiles = 7});

  final int tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth >= 1250
          ? 7
          : c.maxWidth < 480
          ? 2
          : 4;
      const gap = 16.0;
      final width = ((c.maxWidth - gap * (cols - 1)) / cols).floorToDouble();
      return _Stack([
        Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < tiles; i++)
              SizedBox(
                width: width,
                child: const AppCard(
                  radius: AppRadius.md,
                  padding: EdgeInsets.all(16),
                  child: Shimmer(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            ShimmerBox(width: 32, height: 32, radius: 8),
                            SizedBox(width: 8),
                            Expanded(child: _Bar(0.6, height: 24)),
                          ],
                        ),
                        SizedBox(height: 16),
                        _Bar(0.7, height: 12),
                        SizedBox(height: 16),
                        ShimmerBox(height: 12),
                        SizedBox(height: 8),
                        ShimmerBox(height: 12),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const CardSkeleton(rows: 4),
        const CardSkeleton(rows: 4, columns: 1),
      ]);
    },
  );
}

/// A tracking page that is loading: the map, with its list of trucks.
class MapPageSkeleton extends StatelessWidget {
  const MapPageSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    const map = Shimmer(
      child: ShimmerBox(
        width: double.infinity,
        height: double.infinity,
        radius: AppRadius.lg,
      ),
    );
    const list = SingleChildScrollView(
      physics: NeverScrollableScrollPhysics(),
      child: ShimmerCards(cards: 8, height: 88),
    );
    return Padding(
      padding: AppSpacing.pageInsets(context),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth < 900
            ? const Column(
                children: [
                  Expanded(flex: 3, child: map),
                  SizedBox(height: 16),
                  Expanded(flex: 2, child: list),
                ],
              )
            : const Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(width: 360, child: list),
                  SizedBox(width: 16),
                  Expanded(child: map),
                ],
              ),
      ),
    );
  }
}

/// Fades its child in once, when it first appears (150 ms) — content
/// replacing a skeleton arrives softly instead of popping in. Skipped when
/// the device asks for reduced motion.
class FadeIn extends StatefulWidget {
  const FadeIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 150),
  });

  final Widget child;
  final Duration duration;

  @override
  State<FadeIn> createState() => _FadeInState();
}

class _FadeInState extends State<FadeIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.status == AnimationStatus.dismissed) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: CurvedAnimation(parent: _c, curve: Curves.easeOut),
      child: widget.child,
    );
  }
}
