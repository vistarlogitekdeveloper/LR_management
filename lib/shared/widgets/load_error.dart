import 'package:flutter/material.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import 'app_button.dart';
import '../../core/theme/app_type.dart';

/// Shown in place of a list whose load failed and has nothing cached, so a
/// failure never reads as "nothing found". Says what happened and offers
/// one tap to try again.
class LoadErrorCard extends StatelessWidget {
  const LoadErrorCard({
    super.key,
    required this.what,
    required this.error,
    required this.onRetry,
    this.retrying = false,
  });

  /// What failed to load, e.g. "LRs".
  final String what;
  final Object error;
  final VoidCallback onRetry;
  final bool retrying;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: 24,
            color: AppColors.danger,
          ),
          const SizedBox(height: 8),
          Text(
            'Could not load $what',
            style: const TextStyle(
              color: AppColors.ink,
              fontWeight: FontWeight.w700,
              fontSize: AppType.title,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            friendlyErrorMessage(error),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.slate,
              fontSize: AppType.body,
            ),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: 'Retry',
            icon: Icons.refresh_outlined,
            loading: retrying,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}

/// A one-line warning above a list that is still showing earlier data
/// because the latest refresh failed.
class StaleDataBanner extends StatelessWidget {
  const StaleDataBanner({
    super.key,
    required this.onRetry,
    this.retrying = false,
  });

  final VoidCallback onRetry;
  final bool retrying;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
      decoration: BoxDecoration(
        color: AppColors.warn.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.warning_amber_outlined,
            size: 16,
            color: AppColors.warn,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'Could not refresh. Showing the last loaded list.',
              style: TextStyle(color: AppColors.ink, fontSize: AppType.body),
            ),
          ),
          AppButton(
            label: 'Retry',
            kind: BtnKind.ghost,
            small: true,
            loading: retrying,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
