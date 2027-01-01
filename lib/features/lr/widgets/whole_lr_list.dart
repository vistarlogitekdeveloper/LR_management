import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/widgets/load_error.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import '../providers/lr_providers.dart';
import '../../../core/theme/app_type.dart';

/// Builds its content from every LR the user may see, and until they are all
/// here says so instead of showing figures made from a part of them.
class WholeLrList extends ConsumerWidget {
  const WholeLrList({super.key, required this.builder, this.showPart = false});

  final Widget Function(BuildContext context, List<LorryReceipt> lrs) builder;

  /// Show the rows that have arrived, under a line that more are coming. For a
  /// screen where the newest LRs are of use on their own.
  final bool showPart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final load = ref.watch(lrListLoadProvider);
    final lrs = ref.watch(lrListProvider);
    if (load == LrListLoad.complete) return builder(context, lrs);

    final failed = load == LrListLoad.failed;
    final notifier = ref.watch(lrListProvider.notifier);
    if (showPart && lrs.isNotEmpty) {
      return Column(
        children: [
          _PartNotice(
            count: lrs.length,
            failed: failed,
            onRetry: () => notifier.refresh(force: true),
          ),
          Expanded(child: builder(context, lrs)),
        ],
      );
    }
    return SingleChildScrollView(
      padding: AppSpacing.pageInsets(context),
      child: failed
          ? LoadErrorCard(
              what: 'the LRs',
              error: notifier.lastError ?? 'No data',
              onRetry: () => notifier.refresh(force: true),
            )
          : const ShimmerCards(cards: 6),
    );
  }
}

class _PartNotice extends StatelessWidget {
  const _PartNotice({
    required this.count,
    required this.failed,
    required this.onRetry,
  });

  final int count;
  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: AppColors.warn.withValues(alpha: 0.1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              failed
                  ? 'Only the newest $count LRs could be loaded.'
                  : 'The newest $count LRs. Older ones are still loading, '
                        'so the counts will grow.',
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: AppType.body,
              ),
            ),
          ),
          if (failed)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}
