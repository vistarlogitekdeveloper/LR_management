import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_type.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import '../providers/lr_pages_provider.dart';

/// Under the last row: how much is loaded, and the next page's progress.
class LrListEnd extends StatelessWidget {
  final LrPages pages;
  final void Function({bool retry}) onMore;
  const LrListEnd({super.key, required this.pages, required this.onMore});

  @override
  Widget build(BuildContext context) {
    if (!pages.hasMore) return const SizedBox.shrink();
    // The next rows, where they will appear.
    if (pages.loadingMore) return const ShimmerRows(rows: 3);
    final failed = pages.moreError != null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [
          Text(
            failed
                ? 'Could not load more LRs.'
                : 'Showing ${pages.rows.length} of ${pages.total}',
            style: TextStyle(
              color: failed ? AppColors.danger : AppColors.slate,
              fontSize: AppType.small,
            ),
          ),
          TextButton(
            onPressed: pages.loading ? null : () => onMore(retry: failed),
            child: Text(failed ? 'Retry' : 'Load more'),
          ),
        ],
      ),
    );
  }
}
