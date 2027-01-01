import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/load_error.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import '../../../shared/widgets/pills.dart';
import '../../../shared/widgets/section_title.dart';
import '../../lr/providers/lr_pages_provider.dart';
import '../../lr/widgets/lr_list_end.dart';
import '../../shell/widgets/app_topbar.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';

/// The three stages of an LR side by side, or under each other when narrow.
/// Each column loads its newest LRs and says how many there are in all.
class WarehouseScreen extends StatelessWidget {
  const WarehouseScreen({super.key});

  static const stages = [
    LrStatus.booked,
    LrStatus.inTransit,
    LrStatus.delivered,
  ];

  /// What the route does on entry.
  static Future<void> refresh(WidgetRef ref) => Future.wait([
    for (final s in stages)
      ref.read(warehousePagesProvider(s).notifier).refresh(),
  ]);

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
            child: LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= Breakpoints.wide;
                final mobile = c.maxWidth < Breakpoints.phone;
                final cols = <Widget>[
                  _Column(
                    status: LrStatus.booked,
                    icon: Icons.inventory_2_outlined,
                    tint: AppColors.plumLight,
                    mobile: mobile,
                  ),
                  _Column(
                    status: LrStatus.inTransit,
                    icon: Icons.local_shipping_outlined,
                    tint: AppColors.orange,
                    mobile: mobile,
                  ),
                  _Column(
                    status: LrStatus.delivered,
                    icon: Icons.check_circle_outline,
                    tint: AppColors.ok,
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
                              if (i < cols.length - 1)
                                const SizedBox(width: 16),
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
            ),
          ),
        ],
      ),
    );
  }
}

class _Column extends ConsumerWidget {
  final LrStatus status;
  final IconData icon;
  final Color tint;
  final bool mobile;

  const _Column({
    required this.status,
    required this.icon,
    required this.tint,
    this.mobile = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pages = ref.watch(warehousePagesProvider(status));
    final notifier = ref.watch(warehousePagesProvider(status).notifier);
    final lrs = pages.rows;
    // Nothing is known yet: neither a count nor "Empty" would be true.
    final unknown = lrs.isEmpty && (pages.loading || pages.error != null);
    return AppCard(
      padding: EdgeInsets.all(mobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(
            icon: icon,
            title: unknown
                ? status.label
                : '${status.label}  •  ${pages.total}',
          ),
          if (pages.error != null && lrs.isEmpty)
            LoadErrorCard(
              what: 'the LRs',
              error: pages.error!,
              retrying: pages.loading,
              onRetry: () => notifier.refresh(force: true),
            )
          else if (unknown)
            const ShimmerRows(rows: 3)
          else if (lrs.isEmpty)
            Padding(
              padding: EdgeInsets.symmetric(vertical: mobile ? 8 : 16),
              child: const Text(
                'Empty',
                style: TextStyle(color: AppColors.slate),
              ),
            )
          else if (pages.error != null)
            StaleDataBanner(
              retrying: pages.loading,
              onRetry: () => notifier.refresh(force: true),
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
          LrListEnd(pages: pages, onMore: notifier.loadMore),
        ],
      ),
    );
  }
}
