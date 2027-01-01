import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/breakpoints.dart';
import '../../core/theme/app_type.dart';
import '../../core/theme/glass.dart';

enum BtnKind { primary, ghost, soft, danger }

class AppButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final BtnKind kind;
  final bool small;
  final bool expanded;

  /// When true the button shows a spinner in place of its icon and ignores
  /// taps — use it while an async action triggered by the button is running.
  final bool loading;

  const AppButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.kind = BtnKind.primary,
    this.small = false,
    this.expanded = false,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    BorderSide? side;
    List<BoxShadow>? shadow;

    switch (kind) {
      case BtnKind.primary:
        bg = AppColors.plum;
        fg = AppColors.white;
        shadow = [
          BoxShadow(
            color: AppColors.plum.withValues(alpha: 0.24),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ];
        break;
      case BtnKind.ghost:
        bg = Glass.tile;
        fg = AppColors.plum;
        side = const BorderSide(color: Glass.line);
        break;
      case BtnKind.soft:
        bg = AppColors.plum.withValues(alpha: 0.08);
        fg = AppColors.plum;
        break;
      case BtnKind.danger:
        bg = AppColors.danger;
        fg = AppColors.white;
        break;
    }

    // Phones: small buttons grow to a 44 px finger target.
    final touch = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    final padding = small
        ? EdgeInsets.symmetric(horizontal: 16, vertical: touch ? 16 : 12)
        : const EdgeInsets.symmetric(horizontal: 16, vertical: 12);

    final child = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: loading ? null : onPressed,
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: kind == BtnKind.primary ? null : bg,
            gradient: kind == BtnKind.primary ? AppColors.plumGradient : null,
            borderRadius: BorderRadius.circular(16),
            border: side != null ? Border.fromBorderSide(side) : null,
            boxShadow: shadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (loading) ...[
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(fg),
                  ),
                ),
                const SizedBox(width: 8),
              ] else if (icon != null) ...[
                Icon(icon, size: 16, color: fg),
                const SizedBox(width: 8),
              ],
              // A long label on a narrow phone is cut short, never overflows.
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fg,
                    fontWeight: FontWeight.w700,
                    fontSize: small ? AppType.small : AppType.body,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return expanded ? SizedBox(width: double.infinity, child: child) : child;
  }
}
