import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../shared/widgets/load_error.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import '../../lr/data/lr_figures.dart';
import '../../lr/providers/lr_pages_provider.dart';

/// Builds its content from the server's sums over every LR the user may see.
/// Until they are here it says so; after a failed refresh the earlier ones stay
/// under a notice.
class LrFiguresView extends ConsumerWidget {
  const LrFiguresView({super.key, required this.builder});

  final Widget Function(BuildContext context, LrFigures figures) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(lrFiguresProvider);
    final figures = state.valueOrNull;
    void retry() => ref.invalidate(lrFiguresProvider);
    if (figures != null) {
      return Column(
        children: [
          if (state.hasError)
            StaleDataBanner(onRetry: retry, retrying: state.isLoading),
          Expanded(child: builder(context, figures)),
        ],
      );
    }
    return SingleChildScrollView(
      padding: AppSpacing.pageInsets(context),
      child: state.hasError && !state.isLoading
          ? LoadErrorCard(
              what: 'the figures',
              error: state.error!,
              onRetry: retry,
            )
          : const ShimmerCards(cards: 6),
    );
  }
}
