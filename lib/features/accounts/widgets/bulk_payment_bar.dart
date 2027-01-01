import '../../../shared/widgets/popup.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/app_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lr/providers/lr_providers.dart';
import '../../reports/providers/reports_providers.dart';
import '../../reports/services/export_service.dart';
import '../data/bulk_payment.dart';
import '../providers/accounts_providers.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

/// The bar above the Accounts list: tick all in view, and pay every ticked LR
/// at once (bulk_payment.dart). Only the LRs in the current view count, so a
/// filter change never pays something the user can no longer see.
class BulkPaymentBar extends ConsumerWidget {
  /// The LRs of the view that are loaded.
  final List<LorryReceipt> items;

  /// How many LRs the view has in all. More than [items]: "select all" gets
  /// the others first, with [loadAll], and ticks nothing if that fails.
  final int total;
  final Future<List<LorryReceipt>?> Function()? loadAll;

  /// The view is being read: its rows may be those of the filter before.
  final bool busy;

  /// The user may see transporter amounts (VIEW_TRANSPORTER_RATE).
  final bool showAmounts;
  const BulkPaymentBar({
    super.key,
    required this.items,
    required this.showAmounts,
    int? total,
    this.loadAll,
    this.busy = false,
  }) : total = total ?? items.length;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticked = ref.watch(accountsSelectionProvider);
    final selected = items.where((l) => ticked.contains(l.id)).toList();
    final all =
        items.isNotEmpty &&
        selected.length == items.length &&
        items.length >= total;
    int count(BulkPayAction a) =>
        selected.where((l) => bulkEligible(l, a)).length;
    final advance = count(BulkPayAction.advance);
    final complete = count(BulkPayAction.complete);
    // Same gate as the MIS download (the server's /reports/billing-sheet.xlsx).
    final canSheet =
        ref.watch(currentUserProvider)?.canDownloadMisXlsx ?? false;
    void setTicked(Set<String> s) =>
        ref.read(accountsSelectionProvider.notifier).state = s;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: selected.isEmpty
            ? AppColors.white
            : AppColors.plum.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected.isEmpty
              ? AppColors.line
              : AppColors.plum.withValues(alpha: 0.35),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                key: const ValueKey('bulk-select-all'),
                tristate: true,
                value: all ? true : (selected.isEmpty ? false : null),
                activeColor: AppColors.plum,
                onChanged: busy
                    ? null
                    : (_) => all
                          ? setTicked(<String>{})
                          : _selectAll(context, ref),
              ),
              Text(
                busy
                    ? 'Loading…'
                    : selected.isEmpty
                    ? 'Select LRs to pay several at once'
                    : '${selected.length} selected',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected.isEmpty ? AppColors.slate : AppColors.plum,
                ),
              ),
            ],
          ),
          if (selected.isNotEmpty) ...[
            AppButton(
              key: const ValueKey('bulk-advance'),
              label: '${BulkPayAction.advance.label} ($advance)',
              kind: BtnKind.soft,
              icon: Icons.savings_outlined,
              small: true,
              onPressed: busy || advance == 0
                  ? null
                  : () => _run(context, ref, selected, BulkPayAction.advance),
            ),
            AppButton(
              key: const ValueKey('bulk-complete'),
              label: '${BulkPayAction.complete.label} ($complete)',
              kind: BtnKind.primary,
              icon: Icons.check_circle_outline,
              small: true,
              onPressed: busy || complete == 0
                  ? null
                  : () => _run(context, ref, selected, BulkPayAction.complete),
            ),
            if (canSheet)
              AppButton(
                key: const ValueKey('bulk-billing-sheet'),
                label: 'Billing Sheet (${selected.length})',
                kind: BtnKind.ghost,
                icon: Icons.table_view_outlined,
                small: true,
                onPressed: () => _billingSheet(context, ref, selected),
              ),
            TextButton(
              onPressed: () => setTicked(<String>{}),
              child: const Text('Clear'),
            ),
          ],
        ],
      ),
    );
  }

  /// Ticks every LR of the view, also those not scrolled to yet.
  Future<void> _selectAll(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final ticks = ref.read(accountsSelectionProvider.notifier);
    final rows = items.length >= total ? items : await loadAll?.call();
    if (rows == null) {
      messenger.showSnackBar(
        errorSnackBar(
          'Not all $total LRs could be loaded, so none was selected. '
          'Please try again.',
        ),
      );
      return;
    }
    ticks.state = {...ticks.state, for (final l in rows) l.id};
  }

  /// Downloads the ticked LRs as the customer billing sheet (one block per
  /// customer; backend services/billingSheet.service.js).
  Future<void> _billingSheet(
    BuildContext context,
    WidgetRef ref,
    List<LorryReceipt> selected,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Preparing billing sheet for ${selected.length} '
          'LR${selected.length == 1 ? '' : 's'}…',
        ),
      ),
    );
    try {
      final bytes = await ref.read(reportsRepositoryProvider).billingSheetXlsx([
        for (final l in selected) l.id,
      ]);
      await ExportService.shareBytes(
        bytes,
        'Billing_Sheet_${ExportService.stamp()}.xlsx',
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar(
          'Could not download the billing sheet: ${friendlyErrorMessage(e)}',
        ),
      );
    }
  }

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    List<LorryReceipt> selected,
    BulkPayAction action,
  ) async {
    final todo = selected.where((l) => bulkEligible(l, action)).toList();
    final total = todo.fold<double>(0, (s, l) => s + bulkAmount(l, action));
    final ok =
        await showAppDialog<bool>(
          context: context,
          builder: (ctx) => AppDialog(
            title: Text(
              '${action.label} · ${todo.length} LR${todo.length == 1 ? '' : 's'}',
            ),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (showAmounts)
                    Text(
                      'Total to release: ${inr(total)}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: AppType.title,
                      ),
                    ),
                  if (selected.length > todo.length)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${selected.length - todo.length} selected LR(s) do not need this and will be skipped.',
                        style: const TextStyle(
                          fontSize: AppType.small,
                          color: AppColors.slate,
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final l in todo)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              '${l.number} · ${l.transporter.name.isEmpty ? '-' : l.transporter.name}'
                              '${showAmounts ? ' · ${inr(bulkAmount(l, action))}' : ''}',
                              style: const TextStyle(fontSize: AppType.small),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Each LR is paid one by one, exactly as with its own button, and '
                    'each sends its usual notification email.',
                    style: TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                key: const ValueKey('bulk-confirm'),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('Pay ${todo.length} & Notify'),
              ),
            ],
          ),
        ) ??
        false;
    if (!ok || !context.mounted) return;
    // The bar can leave the tree while the batch runs (the last LR of a
    // filtered view gets paid): work through the container, not this ref.
    final container = ProviderScope.containerOf(context, listen: false);

    final progress = ValueNotifier<(int, int)>((0, todo.length));
    final navigator = Navigator.of(context, rootNavigator: true);
    showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => PopScope(
        canPop: false,
        child: AppDialog(
          content: ValueListenableBuilder<(int, int)>(
            valueListenable: progress,
            builder: (_, p, _) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinearProgressIndicator(value: p.$2 == 0 ? null : p.$1 / p.$2),
                const SizedBox(height: 16),
                Text(
                  'Paying ${p.$1 < p.$2 ? p.$1 + 1 : p.$2} of ${p.$2}… please keep this open.',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final notifier = container.read(lrListProvider.notifier);
    final result = await runBulkPay(
      selected: todo,
      action: action,
      fresh: (lr) {
        for (final l in container.read(accountsPagesProvider).rows) {
          if (l.id == lr.id) return l;
        }
        return lr;
      },
      pay: (lr) => action == BulkPayAction.advance
          ? notifier.markAdvancePaid(lr.id, lr.version)
          : notifier.completePayment(lr.id, lr.version),
      describe: friendlyErrorMessage,
      onProgress: (done, total) => progress.value = (done, total),
    );
    navigator.pop();
    progress.dispose();
    // Failures stay ticked for a retry; the rest are cleared.
    container.read(accountsSelectionProvider.notifier).state = {
      for (final f in result.failed) f.lr.id,
    };
    if (!navigator.mounted) return;
    await showAppDialog<void>(
      context: navigator.context,
      builder: (ctx) => AppDialog(
        title: Text(
          result.failed.isEmpty
              ? 'Done'
              : 'Done, with ${result.failed.length} failed',
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${action.done}: ${result.paid.length} LR${result.paid.length == 1 ? '' : 's'}.',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.ok,
                  ),
                ),
                if (result.skipped.isNotEmpty)
                  Text(
                    '${result.skipped.length} were already paid by someone else and were skipped.',
                    style: const TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                  ),
                for (final f in result.failed)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '✗ ${f.lr.number}: ${f.message}',
                      style: const TextStyle(
                        fontSize: AppType.small,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                if (result.failed.isNotEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'The failed LRs are still selected — fix the reason and try again.',
                      style: TextStyle(
                        fontSize: AppType.small,
                        color: AppColors.slate,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
