import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/pills.dart';
import '../../../shared/widgets/section_title.dart';
import '../../lr/widgets/whole_lr_list.dart';
import '../../shell/widgets/app_topbar.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';

class WarehouseScreen extends StatelessWidget {
  const WarehouseScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          const AppTopbar(
            title: 'Warehouse',
            subtitle: 'Stage, dispatch, and delivery view',
          ),
          Expanded(
            child: WholeLrList(
              showPart: true,
              builder: (context, lrs) => _Stages(lrs: lrs),
            ),
          ),
        ],
      ),
    );
  }
}

/// The three stages side by side, or under each other when narrow.
class _Stages extends StatelessWidget {
  const _Stages({required this.lrs});

  final List<LorryReceipt> lrs;

  @override
  Widget build(BuildContext context) {
    final booked = lrs.where((l) => l.status == LrStatus.booked).toList();
    final inTransit = lrs.where((l) => l.status == LrStatus.inTransit).toList();
    final delivered = lrs.where((l) => l.status == LrStatus.delivered).toList();

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= Breakpoints.wide;
        final mobile = c.maxWidth < Breakpoints.phone;
        final cols = <Widget>[
          _Column(
            title: 'Booked',
            icon: Icons.inventory_2_outlined,
            tint: AppColors.plumLight,
            lrs: booked,
            mobile: mobile,
          ),
          _Column(
            title: 'In Transit',
            icon: Icons.local_shipping_outlined,
            tint: AppColors.orange,
            lrs: inTransit,
            mobile: mobile,
          ),
          _Column(
            title: 'Delivered',
            icon: Icons.check_circle_outline,
            tint: AppColors.ok,
            lrs: delivered,
            mobile: mobile,
          ),
        ];
        final gap = mobile ? 8.0 : 16.0;
        return SingleChildScrollView(
          padding: AppSpacing.pageInsets(context),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < cols.length; i++) ...[
                      Expanded(child: cols[i]),
                      if (i < cols.length - 1) const SizedBox(width: 16),
                    ],
                  ],
                )
              : Column(
                  children: [
                    for (var i = 0; i < cols.length; i++) ...[
                      cols[i],
                      if (i < cols.length - 1) SizedBox(height: gap),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

class _Column extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color tint;
  final List<LorryReceipt> lrs;
  final bool mobile;

  const _Column({
    required this.title,
    required this.icon,
    required this.tint,
    required this.lrs,
    this.mobile = false,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.all(mobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(icon: icon, title: '$title  •  ${lrs.length}'),
          if (lrs.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: mobile ? 8 : 16),
              child: const Text(
                'Empty',
                style: TextStyle(color: AppColors.slate),
              ),
            ),
          for (final lr in lrs)
            Container(
              margin: EdgeInsets.only(bottom: 8),
              padding: EdgeInsets.all(mobile ? 8 : 16),
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tint.withValues(alpha: 0.18)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lr.number,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      fontSize: mobile ? AppType.body : null,
                    ),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '${lr.consignor.name} → ${lr.consignee.name}',
                    style: TextStyle(
                      color: AppColors.slate,
                      fontSize: AppType.small,
                    ),
                    maxLines: mobile ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  SizedBox(height: 8),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          lr.vehicle.number,
                          style: const TextStyle(
                            fontSize: AppType.small,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        formatDate(lr.date),
                        style: const TextStyle(
                          color: AppColors.slate,
                          fontSize: AppType.small,
                        ),
                      ),
                      const SizedBox(width: 8),
                      PayPill(pay: lr.payType),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
