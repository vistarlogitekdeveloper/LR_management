import 'package:flutter/material.dart';
import '../../../shared/widgets/app_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/pills.dart';
import '../../../shared/widgets/searchable_field.dart';
import '../../../shared/widgets/section_title.dart';
import '../../lr/providers/lr_pages_provider.dart';
import '../providers/reports_providers.dart';
import '../services/export_service.dart';
import '../../../core/theme/app_type.dart';

/// Reports → Daily: the special vehicles on the books, and the halt report
/// download (GET /reports/halts.xlsx — every recorded halt, filterable by
/// period, region and special vehicles only). 30 Oct 2026, migration 254.
class HaltReportCard extends ConsumerStatefulWidget {
  const HaltReportCard({super.key});

  @override
  ConsumerState<HaltReportCard> createState() => _HaltReportCardState();
}

class _HaltReportCardState extends ConsumerState<HaltReportCard> {
  DateTimeRange? _range;
  String? _region;
  bool _specialOnly = false;
  bool _busy = false;

  String _day(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final bytes = await ref
          .read(reportsRepositoryProvider)
          .haltsXlsx(
            from: _range == null ? null : _day(_range!.start),
            to: _range == null ? null : _day(_range!.end),
            regionId: _region,
            special: _specialOnly,
          );
      await ExportService.shareBytes(
        bytes,
        'Halt_Report_${ExportService.stamp()}.xlsx',
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Halt report generated')),
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not generate the halt report: $e'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final regions = {
      for (final r
          in ref.watch(lrRegionsProvider).valueOrNull ??
              const <({String id, String name})>[])
        r.id: r.name,
    };
    final special = ref.watch(specialLrsProvider).valueOrNull;
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle(
            icon: Icons.pause_circle_outline,
            title: 'Halt report & special vehicles',
          ),
          const SizedBox(height: 8),
          const Text(
            'Every recorded halt with start, end, duration, location and the '
            'reason given. Special vehicles are recorded from 1 hour.',
            style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.date_range_outlined, size: 20),
                label: Text(
                  _range == null
                      ? 'All dates'
                      : '${formatDate(_range!.start)} – ${formatDate(_range!.end)}',
                ),
                onPressed: () async {
                  final now = DateTime.now();
                  final r = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(now.year - 2),
                    lastDate: now,
                    initialDateRange: _range,
                  );
                  if (r != null) setState(() => _range = r);
                },
              ),
              if (_range != null)
                IconButton(
                  tooltip: 'Clear dates',
                  icon: const Icon(Icons.close_outlined, size: 20),
                  onPressed: () => setState(() => _range = null),
                ),
              if (regions.length > 1)
                SizedBox(
                  width: 180,
                  child: SearchableField<String>(
                    value: _region,
                    options: regions.keys.toList()
                      ..sort((a, b) => regions[a]!.compareTo(regions[b]!)),
                    labelOf: (id) => regions[id] ?? id,
                    hintText: 'All regions',
                    dialogTitle: 'Region',
                    clearable: true,
                    onChanged: (v) => setState(() => _region = v),
                  ),
                ),
              FilterChip(
                key: const ValueKey('halt-report-special'),
                avatar: const Icon(Icons.star_rounded, size: 16),
                label: const Text('Special vehicles only'),
                selected: _specialOnly,
                onSelected: (v) => setState(() => _specialOnly = v),
              ),
              AppButton(
                label: 'Download halt report (Excel)',
                icon: Icons.download_outlined,
                kind: BtnKind.primary,
                small: true,
                loading: _busy,
                onPressed: _busy ? null : _download,
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const SpecialVehiclePill(compact: true),
              const SizedBox(width: 8),
              Text(
                special == null
                    ? 'Special vehicles'
                    : '${special.total} special vehicle LR${special.total == 1 ? '' : 's'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppType.small,
                ),
              ),
            ],
          ),
          if (special != null && special.rows.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final l in special.rows)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '${l.number} · ${l.vehicle.number} · ${l.route} · ${l.status.label}',
                  style: const TextStyle(
                    fontSize: AppType.small,
                    color: AppColors.ink,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            if (special.total > special.rows.length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '…and ${special.total - special.rows.length} more — filter the LR list by '
                  '"Special vehicles" to see them all.',
                  style: const TextStyle(
                    fontSize: AppType.small,
                    color: AppColors.slate,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
