import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/theme/app_type.dart';

/// The plum title bar on top of every popup.
class PopupHeader extends StatelessWidget {
  final Widget title;
  final String? subtitle;
  final IconData? icon;

  /// Shows a close button. [canClose] false greys it out (while saving).
  final VoidCallback? onClose;
  final bool canClose;

  const PopupHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.onClose,
    this.canClose = true,
  });

  static const _titleStyle = TextStyle(
    fontSize: AppType.title,
    fontWeight: FontWeight.w800,
    color: AppColors.white,
    letterSpacing: -0.2,
  );

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 64),
    padding: EdgeInsets.fromLTRB(24, 8, onClose == null ? 24 : 8, 8),
    decoration: const BoxDecoration(gradient: AppColors.plumGradient),
    child: Row(
      children: [
        if (icon != null) ...[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: AppColors.white.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(icon, size: 20, color: AppColors.white),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              DefaultTextStyle(style: _titleStyle, child: title),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: AppType.small,
                    color: AppColors.white.withValues(alpha: 0.88),
                  ),
                ),
            ],
          ),
        ),
        if (onClose != null)
          IconButton(
            tooltip: 'Close',
            onPressed: canClose ? onClose : null,
            icon: const Icon(Icons.close_outlined),
            color: AppColors.white,
            disabledColor: AppColors.white.withValues(alpha: 0.5),
          ),
      ],
    ),
  );
}

/// An [AlertDialog] with the [PopupHeader] as its title.
class AppDialog extends StatelessWidget {
  final Widget? title;
  final IconData? icon;
  final Widget? content;
  final List<Widget>? actions;
  final bool scrollable;

  const AppDialog({
    super.key,
    this.title,
    this.icon,
    this.content,
    this.actions,
    this.scrollable = false,
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    titlePadding: EdgeInsets.zero,
    title: title == null ? null : PopupHeader(title: title!, icon: icon),
    contentPadding: const EdgeInsets.all(24),
    content: content,
    actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
    actions: actions,
    scrollable: scrollable,
  );
}
