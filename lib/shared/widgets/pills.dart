import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../models/lr_models.dart';

/// LR status: a symbol plus a word, in a colour dark enough to read on its
/// tint (4.5:1 or better), so it still reads in a black-and-white print or
/// for a colour-blind user.
class StatusPill extends StatelessWidget {
  final LrStatus status;
  const StatusPill({super.key, required this.status});

  /// Text and symbol colours, darkened from the brand tones for contrast.
  static Color colorOf(LrStatus status) => switch (status) {
    LrStatus.delivered => const Color(0xFF157A52),
    LrStatus.inTransit => const Color(0xFFA14A00),
    LrStatus.booked => AppColors.plumLight,
    LrStatus.cancelled => const Color(0xFFB3261E),
  };

  static IconData iconOf(LrStatus status) => switch (status) {
    LrStatus.delivered => Icons.check_circle_outline,
    LrStatus.inTransit => Icons.local_shipping_outlined,
    LrStatus.booked => Icons.schedule_outlined,
    LrStatus.cancelled => Icons.cancel_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final fg = colorOf(status);
    return _Pill(
      text: status.label,
      fg: fg,
      bg: fg.withValues(alpha: 0.12),
      icon: iconOf(status),
    );
  }
}

/// Billing (To Be Billed / To Be Received / Paid): outlined, so it never looks like a status.
class PayPill extends StatelessWidget {
  final PayType pay;
  const PayPill({super.key, required this.pay});

  @override
  Widget build(BuildContext context) {
    final fg = switch (pay) {
      PayType.tbb => AppColors.plum,
      PayType.tbr => const Color(0xFFB3261E),
      PayType.paid => const Color(0xFF157A52),
    };
    return _Pill(text: pay.label, fg: fg, bg: AppColors.white, outlined: true);
  }
}

class _Pill extends StatelessWidget {
  final String text;
  final Color fg;
  final Color bg;
  final IconData? icon;
  final bool outlined;
  const _Pill({
    required this.text,
    required this.fg,
    required this.bg,
    this.icon,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: icon == null ? 10 : 8,
        vertical: outlined ? 3 : 4,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: outlined ? Border.all(color: fg.withValues(alpha: 0.45)) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: TextStyle(
              color: fg,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

/// "★ Special vehicle" (migration 254): a trip watched closely — badged on
/// every LR screen, the print and the tracking map.
class SpecialVehiclePill extends StatelessWidget {
  final bool compact;
  const SpecialVehiclePill({super.key, this.compact = false});

  static const color = Color(0xFFE65100);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 10,
        vertical: compact ? 2 : 4,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.star_rounded,
            color: Colors.white,
            size: compact ? 11 : 13,
          ),
          const SizedBox(width: 3),
          Text(
            compact ? 'SPECIAL' : 'Special vehicle',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: compact ? 10 : 12,
            ),
          ),
        ],
      ),
    );
  }
}
