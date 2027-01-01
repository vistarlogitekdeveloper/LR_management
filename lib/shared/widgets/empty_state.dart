import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_type.dart';

/// "Nothing here" that says why and what to do next: a tinted icon, a short
/// title, one line of help and, when there is one, the next step as a button.
/// Used for lists that are empty, and for filters that match nothing (offer
/// "Clear filters" there).
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  /// Tighter, for a card inside a page rather than a whole page.
  final bool compact;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final box = compact ? 48.0 : 64.0;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: compact ? 24 : 32,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: box,
                height: box,
                decoration: BoxDecoration(
                  color: AppColors.plum.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(compact ? 16 : 24),
                ),
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: compact ? 24 : 30,
                  color: AppColors.plum,
                ),
              ),
              SizedBox(height: compact ? 8 : 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppType.title,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: AppType.body,
                    height: 1.4,
                    color: AppColors.slate,
                  ),
                ),
              ],
              if (action != null) ...[SizedBox(height: 16), action!],
            ],
          ),
        ),
      ),
    );
  }
}
