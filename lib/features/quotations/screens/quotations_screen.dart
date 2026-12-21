import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../masters/widgets/master_actions.dart';
import '../../reports/services/export_service.dart';
import '../../shell/widgets/app_topbar.dart';
import '../data/quotation_models.dart';
import '../data/quotation_workbook.dart';
import '../providers/quotation_providers.dart';
import '../widgets/quotation_pdf.dart';

/// Quotations: search, filter by status, open, download the PDF or the list
/// as Excel, delete.
class QuotationsScreen extends ConsumerWidget {
  const QuotationsScreen({super.key});

  static Color statusColor(QuotationStatus s) => switch (s) {
    QuotationStatus.draft => AppColors.slate,
    QuotationStatus.sent => AppColors.orange,
    QuotationStatus.accepted => AppColors.ok,
    QuotationStatus.rejected => AppColors.red,
  };

  Future<void> _pdf(BuildContext context, WidgetRef ref, Quotation q) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final full = await ref.read(quotationRepositoryProvider).get(q.id);
      final bytes = await buildQuotationPdf(full);
      await ExportService.shareBytes(
        bytes,
        'Quotation_${full.number.replaceAll('/', '-')}.pdf',
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    }
  }

  /// The quotations on screen (same search and status filter) with their
  /// rate rows, as an Excel file.
  Future<void> _excel(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final busy = ref.read(quotationExportBusyProvider.notifier);
    busy.state = true;
    try {
      final repo = ref.read(quotationRepositoryProvider);
      final rows = await ref.read(quotationListProvider.future);
      if (rows.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('No quotations to download.')),
        );
        return;
      }
      // The list has no rate rows; load each quotation, a few at a time.
      final full = <Quotation>[];
      for (var i = 0; i < rows.length; i += 6) {
        full.addAll(
          await Future.wait(rows.skip(i).take(6).map((q) => repo.get(q.id))),
        );
      }
      final bytes = buildQuotationsWorkbook(full);
      if (bytes == null) throw Exception('Could not build the Excel file');
      await ExportService.shareBytes(
        bytes,
        'Quotations_${ExportService.stamp()}.xlsx',
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e))));
    } finally {
      busy.state = false;
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, Quotation q) async {
    final ok = await MasterActions.confirmDelete(
      context: context,
      label: 'quotation ${q.number}',
    );
    if (!ok) return;
    try {
      await ref.read(quotationRepositoryProvider).delete(q.id);
      ref.invalidate(quotationListProvider);
    } catch (e) {
      if (context.mounted) MasterActions.showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(quotationListProvider);
    final status = ref.watch(quotationStatusFilterProvider);
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final pad = mobile ? 14.0 : 28.0;
    return Scaffold(
      backgroundColor: AppColors.mist,
      body: Column(
        children: [
          AppTopbar(
            title: 'Quotations',
            subtitle: 'Transportation service quotations',
            actions: [
              AppButton(
                label: 'Refresh',
                icon: Icons.refresh_rounded,
                kind: BtnKind.ghost,
                small: true,
                onPressed: () => ref.invalidate(quotationListProvider),
              ),
              AppButton(
                key: const ValueKey('quotation-excel'),
                label: 'Download Excel',
                icon: Icons.file_download_outlined,
                kind: BtnKind.soft,
                small: true,
                loading: ref.watch(quotationExportBusyProvider),
                onPressed: () => _excel(context, ref),
              ),
              AppButton(
                key: const ValueKey('quotation-new'),
                label: 'New Quotation',
                icon: Icons.add_rounded,
                small: true,
                onPressed: () => context.go('/quotations/new'),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, pad, pad, 0),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: mobile ? double.infinity : 320,
                  child: TextField(
                    decoration: const InputDecoration(
                      isDense: true,
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search number or customer',
                    ),
                    onSubmitted: (v) =>
                        ref.read(quotationSearchProvider.notifier).state = v,
                  ),
                ),
                ChoiceChip(
                  label: const Text('All'),
                  selected: status == null,
                  onSelected: (_) =>
                      ref.read(quotationStatusFilterProvider.notifier).state =
                          null,
                ),
                for (final s in QuotationStatus.values)
                  ChoiceChip(
                    label: Text(s.label),
                    selected: status == s,
                    onSelected: (_) =>
                        ref.read(quotationStatusFilterProvider.notifier).state =
                            s,
                  ),
              ],
            ),
          ),
          Expanded(
            child: async.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text(friendlyErrorMessage(e))),
              data: (rows) => rows.isEmpty
                  ? Center(
                      child: Text(
                        'No quotations yet. Click New Quotation to make one.',
                        style: TextStyle(color: AppColors.slate),
                      ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.all(pad),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final q = rows[i];
                        return AppCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () =>
                                      context.go('/quotations/${q.id}'),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        q.number,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${q.customerName} · ${quotationDate(q.date)} · '
                                        '${q.lineCount} rate row${q.lineCount == 1 ? '' : 's'}'
                                        '${q.createdByName.isEmpty ? '' : ' · ${q.createdByName}'}',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          color: AppColors.slate,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Chip(
                                label: Text(q.status.label),
                                labelStyle: TextStyle(
                                  color: statusColor(q.status),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Download PDF',
                                icon: const Icon(Icons.picture_as_pdf_outlined),
                                onPressed: () => _pdf(context, ref, q),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _delete(context, ref, q),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
