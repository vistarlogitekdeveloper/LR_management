import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/load_error.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import '../../../shared/widgets/pills.dart';
import '../../../shared/widgets/searchable_field.dart';
import '../../auth/providers/auth_provider.dart';
import '../../masters/providers/master_providers.dart';
import '../../masters/widgets/master_actions.dart';
import '../../shell/widgets/app_topbar.dart';
import '../providers/lr_providers.dart';
import '../utils/manual_lr_number.dart';
import '../widgets/balance_request.dart';
import '../../../core/utils/debouncer.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../shared/widgets/table_scroll.dart';
import '../../../core/theme/breakpoints.dart';

/// Confirm + delete an LR from the list. Calls the same notifier.remove ->
/// DELETE /lrs/:id used by the detail screen; the list refreshes from state.
Future<void> _confirmDeleteLr(
  BuildContext context,
  WidgetRef ref,
  LorryReceipt lr,
) async {
  final ok = await showConfirmDialog(
    context: context,
    title: 'Delete LR ${lr.number}?',
    message:
        'This cannot be undone. The LR record will be removed from the system.',
    confirmLabel: 'Delete LR',
  );
  if (!ok || !context.mounted) return;
  try {
    await ref.read(lrListProvider.notifier).remove(lr.id);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('LR ${lr.number} deleted')));
    }
  } catch (e) {
    if (context.mounted) MasterActions.showError(context, e);
  }
}

/// Confirm + send an LR to Accounts for payment. Reuses the same
/// notifier.sendForPayment -> POST /lrs/:id/send-for-payment used by the detail
/// screen; the row updates from state (the action then hides itself).
Future<void> _confirmSendForPayment(
  BuildContext context,
  WidgetRef ref,
  LorryReceipt lr,
) async {
  final ok = await showConfirmDialog(
    context: context,
    title: 'Send LR ${lr.number} for payment?',
    message:
        'This notifies the Accounts team by email and adds this LR to their '
        'payment queue. This can only be done once.',
    confirmLabel: 'Send for payment',
  );
  if (!ok || !context.mounted) return;
  try {
    await ref.read(lrListProvider.notifier).sendForPayment(lr.id, lr.version);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('LR ${lr.number} sent to Accounts for payment')),
      );
    }
  } catch (e) {
    if (context.mounted) MasterActions.showError(context, e);
  }
}

class LrListScreen extends ConsumerWidget {
  const LrListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lrs = ref.watch(filteredLrsProvider);
    final loading = ref.watch(lrListLoadingProvider);
    final loadError = ref.watch(lrListErrorProvider);
    Future<void> retry() async {
      ref.read(lrListLoadingProvider.notifier).state = true;
      try {
        await loadLrList(ref, force: true);
      } finally {
        ref.read(lrListLoadingProvider.notifier).state = false;
      }
    }

    final filter = ref.watch(lrFilterProvider);
    final user = ref.watch(currentUserProvider);
    final canDelete = user?.canDeleteLr ?? false;
    // Transporter-side amount (the Freight column) hides without the perm.
    final canViewTransporterRate = user?.canViewTransporterRate ?? false;
    // The ops user who creates/manages LRs is the one who sends it to Accounts.
    final canSend =
        (user?.canCreateLr ?? false) ||
        (user?.canEditLr ?? false) ||
        (user?.canAdmin ?? false);
    final mobile = MediaQuery.sizeOf(context).width < Breakpoints.phone;

    return Scaffold(
      backgroundColor: AppColors.mist,
      body: Column(
        children: [
          AppTopbar(
            title: 'Lorry Receipts',
            subtitle: loading && lrs.isEmpty
                ? 'Loading…'
                : '${lrs.length} ${lrs.length == 1 ? 'record' : 'records'}',
            actions: [
              AppButton(
                label: 'Create LR',
                icon: Icons.add_outlined,
                onPressed: () => context.go('/lrs/new'),
              ),
            ],
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppColors.plum,
              onRefresh: retry,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: AppSpacing.pageInsets(context),
                child: AppCard(
                  padding: EdgeInsets.all(mobile ? 12 : 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _FilterBar(filter: filter),
                      const SizedBox(height: 14),
                      if (loadError != null && lrs.isNotEmpty)
                        StaleDataBanner(onRetry: retry, retrying: loading),
                      _LrTable(
                        lrs: lrs,
                        loading: loading,
                        error: loadError,
                        onRetry: retry,
                        filtered: filter.isActive,
                        onClearFilters: () {
                          _FilterBar.searchController.clear();
                          ref.read(lrFilterProvider.notifier).state =
                              const LrFilter();
                        },
                        onCreate: (user?.canCreateLr ?? false)
                            ? () => context.go('/lrs/new')
                            : null,
                        canViewTransporterRate: canViewTransporterRate,
                        onDelete: canDelete
                            ? (lr) => _confirmDeleteLr(context, ref, lr)
                            : null,
                        onSendForPayment: canSend
                            ? (lr) => _confirmSendForPayment(context, ref, lr)
                            : null,
                        // The same people (server: LR_CREATE / LR_EDIT / admin).
                        canRequestBalance: canSend,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterBar extends ConsumerWidget {
  final LrFilter filter;
  const _FilterBar({required this.filter});

  /// One search box per screen, so one shared timer is enough.
  static final _searchDebounce = Debouncer();

  /// Kept here so "Clear filters" can empty the box as well.
  static final searchController = TextEditingController();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, c) {
        final mobile = c.maxWidth < Breakpoints.phone;
        final fieldStyle = TextStyle(
          fontSize: mobile ? 13 : 14,
          color: AppColors.ink,
        );

        final search = TextField(
          controller: searchController,
          style: fieldStyle,
          decoration: InputDecoration(
            isDense: mobile,
            hintText: mobile ? 'Search…' : 'Search LR, party, vehicle, EWB…',
            prefixIcon: const Icon(
              Icons.search_outlined,
              color: AppColors.slate,
            ),
          ),
          onChanged: (v) => _searchDebounce(() {
            if (!context.mounted) return;
            ref
                .read(lrFilterProvider.notifier)
                .update((s) => s.copyWith(query: v));
          }),
        );

        final status = SearchableField<LrStatus>(
          value: filter.status,
          options: LrStatus.values,
          labelOf: (s) => s.label,
          hintText: 'All status',
          dialogTitle: 'Select status',
          clearable: true,
          onChanged: (v) => ref
              .read(lrFilterProvider.notifier)
              .update(
                (s) => v == null
                    ? s.copyWith(clearStatus: true)
                    : s.copyWith(status: v),
              ),
        );

        final route = SearchableField<String>(
          value: filter.route,
          options: ref.watch(routesProvider).map((r) => r.name).toList(),
          labelOf: (r) => r,
          hintText: 'All routes',
          dialogTitle: 'Select route',
          clearable: true,
          onChanged: (v) => ref
              .read(lrFilterProvider.notifier)
              .update(
                (s) => v == null
                    ? s.copyWith(clearRoute: true)
                    : s.copyWith(route: v),
              ),
        );

        // Region options derived from the loaded LRs. Label = the DB region
        // name (region_name, joined server-side), falling back to the short
        // code embedded in the LR number ({prefix}/{REGION}/{FY}/{seq}) for
        // older responses. Shown whenever at least one region is present.
        final regionLabels = <String, String>{};
        for (final lr in ref.watch(lrListProvider)) {
          final rid = lr.regionId;
          if (rid == null || rid.isEmpty) continue;
          final name = lr.regionName;
          if (name != null && name.isNotEmpty) {
            regionLabels[rid] = name;
          } else {
            final code = regionCodeFromLrNumber(lr.number);
            if (code != null) regionLabels.putIfAbsent(rid, () => code);
          }
        }
        final regionIds = regionLabels.keys.toList()
          ..sort((a, b) => regionLabels[a]!.compareTo(regionLabels[b]!));
        final hasRegions = regionIds.isNotEmpty;
        final region = SearchableField<String>(
          value: filter.region,
          options: regionIds,
          labelOf: (id) => regionLabels[id] ?? id,
          hintText: 'All regions',
          dialogTitle: 'Select region',
          clearable: true,
          onChanged: (v) => ref
              .read(lrFilterProvider.notifier)
              .update(
                (s) => v == null
                    ? s.copyWith(clearRegion: true)
                    : s.copyWith(region: v),
              ),
        );

        final dateRange = _DateRangeField(
          from: filter.fromDate,
          to: filter.toDate,
          onChanged: (r) => ref
              .read(lrFilterProvider.notifier)
              .update(
                (s) => r == null
                    ? s.copyWith(clearDates: true)
                    : s.copyWith(fromDate: r.start, toDate: r.end),
              ),
        );

        final special = FilterChip(
          key: const ValueKey('lr-filter-special'),
          avatar: Icon(
            Icons.star_rounded,
            size: 16,
            color: filter.specialOnly ? Colors.white : SpecialVehiclePill.color,
          ),
          label: const Text('Special'),
          selected: filter.specialOnly,
          selectedColor: SpecialVehiclePill.color,
          labelStyle: TextStyle(
            color: filter.specialOnly ? Colors.white : AppColors.ink,
            fontWeight: FontWeight.w700,
          ),
          showCheckmark: false,
          tooltip: 'Special vehicles only',
          onSelected: (v) => ref
              .read(lrFilterProvider.notifier)
              .update((s) => s.copyWith(specialOnly: v)),
        );

        if (mobile) {
          // Search + dropdown filters share one row; the date range gets its
          // own full-width row beneath so nothing is cramped on narrow screens.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(flex: 5, child: search),
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: status),
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: route),
                  if (hasRegions) ...[
                    const SizedBox(width: 8),
                    Expanded(flex: 4, child: region),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: dateRange),
                  const SizedBox(width: 8),
                  special,
                ],
              ),
            ],
          );
        }

        // Wider screens: every filter shares one row via flex — dynamically
        // sized to the available width, so it never wraps or scrolls no matter
        // how many filters are shown.
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(flex: 5, child: search),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: status),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: route),
            if (hasRegions) ...[
              const SizedBox(width: 12),
              Expanded(flex: 3, child: region),
            ],
            const SizedBox(width: 12),
            Expanded(flex: 4, child: dateRange),
            const SizedBox(width: 12),
            special,
          ],
        );
      },
    );
  }
}

/// Date-range filter styled to match the SearchableField boxes: shows "All
/// dates" until a range is picked, then the range plus a clear (×). Opens the
/// native date-range picker; filtering is inclusive of both endpoints.
class _DateRangeField extends StatelessWidget {
  final DateTime? from;
  final DateTime? to;
  final ValueChanged<DateTimeRange?> onChanged;
  const _DateRangeField({
    required this.from,
    required this.to,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final hasValue = from != null && to != null;
    final text = hasValue
        ? '${formatDate(from!)} – ${formatDate(to!)}'
        : 'All dates';
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () async {
        final now = DateTime.now();
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(now.year - 3),
          lastDate: DateTime(now.year + 1, 12, 31),
          initialDateRange: hasValue
              ? DateTimeRange(start: from!, end: to!)
              : null,
          helpText: 'Filter LRs by date',
          saveText: 'Apply',
        );
        if (picked != null) onChanged(picked);
      },
      child: InputDecorator(
        isEmpty: !hasValue,
        decoration: InputDecoration(
          suffixIcon: hasValue
              ? IconButton(
                  tooltip: 'Clear dates',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: const Icon(
                    Icons.close_outlined,
                    color: AppColors.slate,
                    size: 20,
                  ),
                  onPressed: () => onChanged(null),
                )
              : const Icon(
                  Icons.date_range_outlined,
                  color: AppColors.slate,
                  size: 20,
                ),
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            color: hasValue ? AppColors.ink : AppColors.slate,
          ),
        ),
      ),
    );
  }
}

class _LrTable extends StatefulWidget {
  final List<LorryReceipt> lrs;
  final bool loading;

  /// The last load's failure; with no rows it replaces "No LRs found".
  final Object? error;
  final VoidCallback? onRetry;

  /// A filter or search is narrowing the list; an empty result then offers
  /// [onClearFilters] instead of [onCreate].
  final bool filtered;
  final VoidCallback? onClearFilters;
  final VoidCallback? onCreate;
  final bool canViewTransporterRate;
  final void Function(LorryReceipt lr)? onDelete;
  final void Function(LorryReceipt lr)? onSendForPayment;
  final bool canRequestBalance;
  const _LrTable({
    required this.lrs,
    required this.loading,
    this.error,
    this.onRetry,
    this.filtered = false,
    this.onClearFilters,
    this.onCreate,
    required this.canViewTransporterRate,
    this.onDelete,
    this.onSendForPayment,
    this.canRequestBalance = false,
  });

  @override
  State<_LrTable> createState() => _LrTableState();
}

/// Columns the table can be sorted by (a tap on the header).
enum LrSort {
  number,
  date,
  consignor,
  consignee,
  vehicle,
  route,
  freight,
  status,
}

/// [lrs] ordered by [by]; the original (newest-first) order breaks ties.
List<LorryReceipt> sortLrs(List<LorryReceipt> lrs, LrSort by, bool ascending) {
  int cmpText(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
  int compare(LorryReceipt a, LorryReceipt b) => switch (by) {
    LrSort.number => cmpText(a.number, b.number),
    LrSort.date => a.date.compareTo(b.date),
    LrSort.consignor => cmpText(a.consignor.name, b.consignor.name),
    LrSort.consignee => cmpText(a.consignee.name, b.consignee.name),
    LrSort.vehicle => cmpText(a.vehicle.number, b.vehicle.number),
    LrSort.route => cmpText(a.route, b.route),
    LrSort.freight => a.freight.total.compareTo(b.freight.total),
    LrSort.status => a.status.index.compareTo(b.status.index),
  };
  final indexed = [for (var i = 0; i < lrs.length; i++) (i, lrs[i])];
  indexed.sort((x, y) {
    final c = compare(x.$2, y.$2);
    if (c != 0) return ascending ? c : -c;
    return x.$1.compareTo(y.$1);
  });
  return [for (final e in indexed) e.$2];
}

class _LrTableState extends State<_LrTable> {
  final ScrollController _hController = ScrollController();

  /// Header sort; null keeps the server's newest-first order.
  LrSort? _sortBy;
  bool _ascending = true;
  List<LorryReceipt>? _sortedFrom;
  List<LorryReceipt> _sorted = const [];

  /// All loaded LRs in the chosen order, re-sorted only when the list or the
  /// order changes (not on every scroll that widens the window).
  List<LorryReceipt> get _ordered {
    final by = _sortBy;
    if (by == null) return widget.lrs;
    if (!identical(_sortedFrom, widget.lrs)) {
      _sortedFrom = widget.lrs;
      _sorted = sortLrs(widget.lrs, by, _ascending);
    }
    return _sorted;
  }

  void _sort(LrSort by, bool ascending) => setState(() {
    _sortBy = by;
    _ascending = ascending;
    _sortedFrom = null;
    _visible = _pageSize;
  });

  // LRs are fetched in full and filtered client-side, so rendering every row
  // would build — and, for DataTable, *measure* — hundreds of rows in a single
  // frame: slow to open, and janky on every filter keystroke. Render a window
  // instead and extend it as the user scrolls the enclosing page, so rows
  // append seamlessly while only what's needed is ever built.
  static const _pageSize = 50;
  int _visible = _pageSize;
  ScrollPosition? _outerPos;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The page scroller this table sits inside.
    final pos = Scrollable.maybeOf(context)?.position;
    if (!identical(pos, _outerPos)) {
      _outerPos?.removeListener(_onOuterScroll);
      _outerPos = pos;
      _outerPos?.addListener(_onOuterScroll);
    }
  }

  @override
  void didUpdateWidget(covariant _LrTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Restart the window on a genuinely different result set (search/filter, or
    // a new query) so a fresh query never renders a huge page. But do NOT reset
    // it when the list merely GROWS with the same head — that's progressive
    // streaming appending pages, and resetting mid-scroll would snap the user's
    // position back to the top.
    final old = oldWidget.lrs;
    final now = widget.lrs;
    final headChanged =
        old.isEmpty != now.isEmpty ||
        (old.isNotEmpty && now.isNotEmpty && old.first.id != now.first.id);
    if (headChanged || now.length < old.length) {
      _visible = _pageSize;
    }
  }

  void _onOuterScroll() {
    final pos = _outerPos;
    if (pos == null || !pos.hasContentDimensions) return;
    if (_visible >= widget.lrs.length) return;
    if (pos.pixels >= pos.maxScrollExtent - 600) {
      setState(() {
        final next = _visible + _pageSize;
        _visible = next > widget.lrs.length ? widget.lrs.length : next;
      });
    }
  }

  @override
  void dispose() {
    _outerPos?.removeListener(_onOuterScroll);
    _hController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lrs.isEmpty) {
      // First fetch still in flight → shimmer, not "No LRs found" (which would
      // wrongly read as an empty result while the API is pending).
      if (widget.loading) {
        return const Padding(
          padding: EdgeInsets.only(top: 4),
          child: ShimmerRows(rows: 8),
        );
      }
      final error = widget.error;
      if (error != null && widget.onRetry != null) {
        return LoadErrorCard(
          what: 'LRs',
          error: error,
          onRetry: widget.onRetry!,
        );
      }
      if (widget.filtered) {
        return EmptyState(
          icon: Icons.filter_alt_off_outlined,
          title: 'No LRs match these filters',
          message:
              'Try another status, route or date range, or clear the '
              'filters to see every LR.',
          action: widget.onClearFilters == null
              ? null
              : AppButton(
                  label: 'Clear filters',
                  icon: Icons.filter_alt_off_outlined,
                  kind: BtnKind.ghost,
                  onPressed: widget.onClearFilters,
                ),
        );
      }
      return EmptyState(
        icon: Icons.description_outlined,
        title: 'No LRs yet',
        message: 'Lorry receipts you create appear here, newest first.',
        action: widget.onCreate == null
            ? null
            : AppButton(
                label: 'Create LR',
                icon: Icons.add_outlined,
                onPressed: widget.onCreate,
              ),
      );
    }
    // Only the current window is built; more rows append as the page scrolls.
    final ordered = _ordered;
    final lrs = _visible >= ordered.length
        ? ordered
        : ordered.take(_visible).toList();
    // Sortable columns in on-screen order; the action column comes first.
    final sortable = <LrSort>[
      LrSort.number,
      LrSort.date,
      LrSort.consignor,
      LrSort.consignee,
      LrSort.vehicle,
      LrSort.route,
      if (widget.canViewTransporterRate) LrSort.freight,
      LrSort.status,
    ];
    DataColumnSortCallback onSort(LrSort by) =>
        (_, ascending) => _sort(by, ascending);
    final sortIndex = _sortBy == null ? null : sortable.indexOf(_sortBy!) + 1;

    return FadeIn(
      child: LayoutBuilder(
        builder: (context, c) {
          // Phones get stacked cards; wider screens get the scrollable table.
          if (c.maxWidth < 720) {
            return Column(
              children: [
                for (final lr in lrs)
                  _LrMobileCard(
                    lr: lr,
                    canViewTransporterRate: widget.canViewTransporterRate,
                    onDelete: widget.onDelete == null
                        ? null
                        : () => widget.onDelete!(lr),
                    onSendForPayment: widget.onSendForPayment == null
                        ? null
                        : () => widget.onSendForPayment!(lr),
                    canRequestBalance: widget.canRequestBalance,
                  ),
              ],
            );
          }
          return Scrollbar(
            controller: _hController,
            thumbVisibility: true,
            child: TableScroll(
              controller: _hController,
              padding: const EdgeInsets.only(bottom: 12),
              child: DataTable(
                sortColumnIndex: sortIndex,
                sortAscending: _ascending,
                headingRowColor: WidgetStatePropertyAll(
                  AppColors.plum.withValues(alpha: 0.05),
                ),
                columnSpacing: 24,
                headingRowHeight: 44,
                dataRowMinHeight: 44,
                dataRowMaxHeight: 48,
                columns: [
                  const DataColumn(label: Text('')),
                  DataColumn(
                    label: const Text('LR Number'),
                    onSort: onSort(LrSort.number),
                  ),
                  DataColumn(
                    label: const Text('Date'),
                    onSort: onSort(LrSort.date),
                  ),
                  DataColumn(
                    label: const Text('Consignor'),
                    columnWidth: flexColumn,
                    onSort: onSort(LrSort.consignor),
                  ),
                  DataColumn(
                    label: const Text('Consignee'),
                    columnWidth: flexColumn,
                    onSort: onSort(LrSort.consignee),
                  ),
                  DataColumn(
                    label: const Text('Vehicle'),
                    onSort: onSort(LrSort.vehicle),
                  ),
                  DataColumn(
                    label: const Text('Route'),
                    columnWidth: flexColumn,
                    onSort: onSort(LrSort.route),
                  ),
                  if (widget.canViewTransporterRate)
                    DataColumn(
                      label: const Text('Freight'),
                      numeric: true,
                      onSort: onSort(LrSort.freight),
                    ),
                  DataColumn(
                    label: const Text('Status'),
                    onSort: onSort(LrSort.status),
                  ),
                  const DataColumn(label: Text('Pay')),
                ],
                rows: [
                  for (final lr in lrs)
                    DataRow(
                      cells: [
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'View',
                                icon: const Icon(
                                  Icons.visibility_outlined,
                                  color: AppColors.plum,
                                  size: 20,
                                ),
                                onPressed: () => context.go('/lrs/${lr.id}'),
                              ),
                              // Print is available as soon as the LR is saved.
                              IconButton(
                                tooltip: 'Print',
                                icon: const Icon(
                                  Icons.print_outlined,
                                  color: AppColors.plum,
                                  size: 20,
                                ),
                                onPressed: () =>
                                    context.go('/lrs/${lr.id}/print'),
                              ),
                              if (widget.onSendForPayment != null &&
                                  !lr.sentForPayment)
                                IconButton(
                                  tooltip: 'Send for Payment',
                                  icon: const Icon(
                                    Icons.forward_to_inbox_outlined,
                                    color: AppColors.ok,
                                    size: 20,
                                  ),
                                  onPressed: () => widget.onSendForPayment!(lr),
                                ),
                              // Once the advance is paid: request the balance
                              // with the POD (or view / replace it).
                              if (widget.canRequestBalance)
                                BalanceRequestIconButton(lr: lr),
                              // Sent-for-payment LRs are locked from deletion.
                              if (widget.onDelete != null && !lr.sentForPayment)
                                IconButton(
                                  tooltip: 'Delete',
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    color: AppColors.danger,
                                    size: 20,
                                  ),
                                  onPressed: () => widget.onDelete!(lr),
                                ),
                            ],
                          ),
                        ),
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                lr.number,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (lr.isSpecialVehicle) ...[
                                const SizedBox(width: 6),
                                const SpecialVehiclePill(compact: true),
                              ],
                            ],
                          ),
                        ),
                        DataCell(Text(formatDate(lr.date))),
                        DataCell(
                          Text(
                            lr.consignor.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataCell(
                          Text(
                            lr.consignee.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        DataCell(Text(lr.vehicle.number)),
                        DataCell(Text(lr.route)),
                        if (widget.canViewTransporterRate)
                          DataCell(Text(inr(lr.freight.total))),
                        DataCell(StatusPill(status: lr.status)),
                        DataCell(PayPill(pay: lr.payType)),
                      ],
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LrMobileCard extends StatelessWidget {
  final LorryReceipt lr;
  final bool canViewTransporterRate;
  final VoidCallback? onDelete;
  final VoidCallback? onSendForPayment;
  final bool canRequestBalance;
  const _LrMobileCard({
    required this.lr,
    required this.canViewTransporterRate,
    this.onDelete,
    this.onSendForPayment,
    this.canRequestBalance = false,
  });

  @override
  Widget build(BuildContext context) {
    final cleared = lr.freight.total > 0 && lr.freight.balance <= 0;
    final meta = [
      formatDate(lr.date),
      if (lr.vehicle.number.isNotEmpty) lr.vehicle.number,
      if (lr.route.isNotEmpty) lr.route,
    ].join(' · ');
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => context.go('/lrs/${lr.id}'),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    lr.number,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                      fontSize: 14,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'View',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.visibility_outlined,
                    color: AppColors.plum,
                    size: 20,
                  ),
                  onPressed: () => context.go('/lrs/${lr.id}'),
                ),
                // Print is available as soon as the LR is saved.
                IconButton(
                  tooltip: 'Print',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(
                    Icons.print_outlined,
                    color: AppColors.plum,
                    size: 20,
                  ),
                  onPressed: () => context.go('/lrs/${lr.id}/print'),
                ),
                if (onSendForPayment != null && !lr.sentForPayment)
                  IconButton(
                    tooltip: 'Send for Payment',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.forward_to_inbox_outlined,
                      color: AppColors.ok,
                      size: 20,
                    ),
                    onPressed: onSendForPayment,
                  ),
                if (canRequestBalance)
                  BalanceRequestIconButton(lr: lr, compact: true),
                // Sent-for-payment LRs are locked from deletion.
                if (onDelete != null && !lr.sentForPayment)
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(
                      Icons.delete_outline,
                      color: AppColors.danger,
                      size: 20,
                    ),
                    onPressed: onDelete,
                  ),
              ],
            ),
            Text(
              '${lr.consignor.name} → ${lr.consignee.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.slate, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                StatusPill(status: lr.status),
                PayPill(pay: lr.payType),
                if (lr.isSpecialVehicle) const SpecialVehiclePill(),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.slate,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  canViewTransporterRate ? inr(lr.freight.total) : '—',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: cleared ? AppColors.ok : AppColors.ink,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
