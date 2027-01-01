import '../../../shared/widgets/popup.dart';
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/app_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/lr_number_format.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/searchable_field.dart';
import '../../../shared/widgets/section_title.dart';
import '../../auth/providers/auth_provider.dart';
import '../../accounts/providers/accounts_providers.dart';
import '../../lr/data/lr_figures.dart';
import '../../lr/providers/lr_pages_provider.dart';
import '../../shell/widgets/app_topbar.dart';
import '../data/reports_repository.dart';
import '../providers/reports_providers.dart';
import '../services/export_service.dart';
import '../widgets/halt_report_card.dart';
import '../widgets/lr_figures_view.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

// Optional date-range for the MIS download. The backend applies ?from&to
// (verified); region / user-wise filtering still needs backend support.
final _misRangeProvider = StateProvider<DateTimeRange?>((ref) => null);
// MIS region_id / created_by filters. Options are derived from the
// accounts-visible LRs (the /admin regions & users endpoints are 403 for the
// accounts role).
final _misRegionProvider = StateProvider<String?>((ref) => null);
final _misCreatorProvider = StateProvider<String?>((ref) => null);
// MIS payment-stage filter (Accounts' "sent for advance"): null = all LRs,
// true = only those sent for payment, false = only those not yet sent.
final _misSentProvider = StateProvider<bool?>((ref) => null);
// MIS: special vehicles only (migration 254).
final _misSpecialProvider = StateProvider<bool>((ref) => false);

// Profit & Loss filters: region, financial year (2026: Apr 2026 – Mar 2027), and
// an optional month of that year. A null month means the whole year. Options for
// the P&L card in the Accounts tab.
final _plRegionProvider = StateProvider<String?>((ref) => null);
final _plYearProvider = StateProvider<int>(
  (ref) => financialYearStart(ref.watch(reportsTodayProvider)),
);
final _plMonthProvider = StateProvider<int?>((ref) => null);
// Optional custom inclusive date range. When set it OVERRIDES year/month, so the
// user can pull an arbitrary span (e.g. 15 May – 15 Jun). null = use year/month.
final _plRangeProvider = StateProvider<DateTimeRange?>((ref) => null);

const _plMonthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
String _plMonthName(int m) => _plMonthNames[(m - 1).clamp(0, 11)];

/// The calendar year of month [m] in the financial year that starts in [fy]:
/// January to March come after the turn of the year.
int _plMonthYear(int fy, int m) => m >= 4 ? fy : fy + 1;

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;
  // The all-financial "Accounts" tab is dropped for users without amount access
  // (operators) — 2 tabs instead of 3. This is the pre-existing coarse role gate
  // (canViewAmounts); the per-field visibility perms below are separate.
  late final bool _canAmounts;
  // Per-field visibility (migration 072) — purely permission-driven: migration
  // grants these perms to every role, so an operator who holds them sees the
  // amounts too, and a super admin revokes per user to hide. Independent of
  // _canAmounts, which only decides whether the all-financial Accounts tab
  // exists (that stays role-gated via canViewAmounts).
  late final bool _showFreight; // transporter-side amounts (freight/total/…)
  late final bool _showMargin; // Vistar margin
  late final bool _showCustomerRate; // customer-side rate / billing
  // Whether the top-bar "Download Excel" serves the server-built MIS workbook
  // instead of the client-side sheet. Only the server computes the transporter
  // payable correctly (balance = freight − advance); the client sheet prints
  // lr.freight.balance, which folds Vistar's margin into what is owed to the
  // transporter. Users the server would 403 keep the client sheet.
  late final bool _canMisXlsx;
  // Date range chosen in the "Download Excel" dialog; null = all dates. Kept so
  // the picker reopens on the last range the user exported.
  DateTimeRange? _exportRange;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    final user = ref.read(currentUserProvider);
    _canAmounts = user?.canViewAmounts ?? false;
    _showFreight = user?.canViewTransporterRate ?? false;
    _showMargin = user?.canViewVistarMargin ?? false;
    _showCustomerRate = user?.canViewCustomerRate ?? false;
    // ANDed with canViewAccounts on purpose. The server would also serve a
    // regional admin (ADMIN_ACCESS is in its gate), but this app deliberately
    // withholds the MIS from them — see the Accounts tab, which hides its own
    // "Download MIS (Excel)" behind canViewAccounts for exactly that reason.
    // Routing the top-bar button on the server gate alone would hand regional
    // admins the accounts-owned billing and payment columns the FE has always
    // kept from them. Drop the second half only as a deliberate policy change.
    _canMisXlsx =
        (user?.canDownloadMisXlsx ?? false) && (user?.canViewAccounts ?? false);
    _tab = TabController(length: _canAmounts ? 3 : 2, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          AppTopbar(
            title: 'Reports',
            subtitle: _canAmounts
                ? 'Daily · Monthly · Accounts'
                : 'Daily · Monthly',
            actions: [
              AppButton(
                label: 'Download Excel',
                icon: Icons.file_download_outlined,
                kind: BtnKind.soft,
                loading: _exporting,
                onPressed: _exporting ? null : _downloadExcel,
              ),
            ],
          ),
          Container(
            color: Glass.bar,
            child: TabBar(
              controller: _tab,
              labelColor: AppColors.plum,
              unselectedLabelColor: AppColors.slate,
              indicatorColor: AppColors.plum,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: AppType.body,
              ),
              tabs: [
                const Tab(text: 'Daily'),
                const Tab(text: 'Monthly'),
                if (_canAmounts) const Tab(text: 'Accounts'),
              ],
            ),
          ),
          Expanded(
            child: LrFiguresView(
              builder: (context, figures) => TabBarView(
                controller: _tab,
                children: [
                  _DailyTab(figures: figures),
                  _MonthlyTab(figures: figures, showFreight: _showFreight),
                  if (_canAmounts) _AccountsTab(figures: figures),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "Download Excel": asks for an optional date range first — the sheet then
  /// holds only the LRs dispatched inside it (null = every LR).
  Future<void> _downloadExcel() async {
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showAppDialog<_ExportRangeChoice>(
      context: context,
      builder: (_) => _ExportRangeDialog(
        initialRange: _exportRange,
        serverSide: _canMisXlsx,
      ),
    );
    // null = cancelled; the mount check covers a pop mid-dialog.
    if (choice == null || !mounted) return;
    setState(() {
      _exportRange = choice.range;
      _exporting = true;
    });
    try {
      if (_canMisXlsx) {
        await _downloadServerMis(messenger, choice.range);
      } else {
        await _exportInApp(messenger, choice.range);
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  /// The sheet the app builds itself, for users the server's MIS is not for.
  /// This and the Tally file are the only things that still need every LR, and
  /// they fetch them when they are asked for.
  Future<void> _exportInApp(
    ScaffoldMessengerState messenger,
    DateTimeRange? range,
  ) async {
    try {
      final rows = await ref.read(lrsForExportProvider)(range);
      if (rows.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(content: Text('No LRs in the selected date range')),
        );
        return;
      }
      await ExportService.exportLrsExcel(
        rows,
        canViewTransporterRate: _showFreight,
        canViewVistarMargin: _showMargin,
        canViewCustomerRate: _showCustomerRate,
        filenameSuffix: range == null
            ? null
            : '${_fileStamp(range.start)}-${_fileStamp(range.end)}',
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            range == null
                ? '${rows.length} LRs exported as Excel'
                : '${rows.length} LRs exported for ${formatDate(range.start)} '
                      '– ${formatDate(range.end)}',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not export: ${friendlyErrorMessage(e)}'),
      );
    }
  }

  /// Pulls the server-built MIS workbook for [range] — byte-identical to the
  /// Accounts tab's "Download MIS (Excel)". Only from/to are sent: the region /
  /// creator / payment-stage filters belong to that tab's filter row, and this
  /// button offers no UI for them, so forwarding their provider values would
  /// silently narrow the export.
  Future<void> _downloadServerMis(
    ScaffoldMessengerState messenger,
    DateTimeRange? range,
  ) async {
    // No lrsInExportRange pre-check on this path: lrListProvider is only a
    // client-side slice of what the server would export (paging stops at
    // maxPages, a failed page walk silently keeps a partial list, and operators
    // are filtered to their own LRs), so an empty local slice is no proof the
    // server has nothing to send.
    String ymd(DateTime d) => d.toIso8601String().substring(0, 10);
    try {
      final bytes = await ref
          .read(reportsRepositoryProvider)
          .misXlsx(
            from: range == null ? null : ymd(range.start),
            to: range == null ? null : ymd(range.end),
          );
      await ExportService.shareBytes(
        bytes,
        'Transport_MIS_${ExportService.stamp()}.xlsx',
      );
      // A large MIS build can outlive the screen; the messenger was captured
      // before the awaits, but posting to a disposed one still throws.
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('MIS Excel generated')),
      );
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(errorSnackBar('Could not generate MIS: $e'));
    }
  }
}

class _DailyTab extends StatelessWidget {
  final LrFigures figures;
  const _DailyTab({required this.figures});

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    final pad = AppSpacing.page(context);
    final gap = mobile ? 8.0 : 24.0;
    return SingleChildScrollView(
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatRow(
            items: [
              ('LRs Today', '${figures.lrsToday}'),
              ('Total LRs', '${figures.lrs}'),
              ('In Transit', '${figures.inTransit}'),
            ],
          ),
          SizedBox(height: gap),
          _BreakdownCard(
            title: 'Route-wise dispatch',
            icon: Icons.alt_route_outlined,
            items: [for (final r in figures.routes) (r.name, '${r.lrs}')],
          ),
          SizedBox(height: mobile ? 8 : 16),
          _BreakdownCard(
            title: 'Vehicle-wise dispatch',
            icon: Icons.local_shipping_outlined,
            items: [for (final v in figures.vehicles) (v.name, '${v.lrs}')],
          ),
          SizedBox(height: mobile ? 8 : 16),
          const HaltReportCard(),
        ],
      ),
    );
  }
}

class _MonthlyTab extends StatelessWidget {
  final LrFigures figures;
  // Already AND-ed with canViewAmounts by the parent — true only when the user
  // may see amounts AND holds VIEW_TRANSPORTER_RATE.
  final bool showFreight;
  const _MonthlyTab({required this.figures, required this.showFreight});

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    final pad = AppSpacing.page(context);
    final gap = mobile ? 8.0 : 24.0;
    final gap2 = mobile ? 8.0 : 16.0;
    return SingleChildScrollView(
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatRow(
            items: [
              if (showFreight)
                ('Total Freight', inr(figures.totalFreight ?? 0)),
              ('Customers Active', '${figures.consignors.length}'),
              ('Vehicles Used', '${figures.vehicles.length}'),
            ],
          ),
          SizedBox(height: gap),
          _BreakdownCard(
            title: 'Customer-wise LR count',
            icon: Icons.people_outline,
            items: [for (final c in figures.consignors) (c.name, '${c.lrs}')],
          ),
          // Customer freight summary is transporter-side amount data — hidden
          // from operators and anyone lacking VIEW_TRANSPORTER_RATE.
          if (showFreight) ...[
            SizedBox(height: gap2),
            AppCard(
              padding: EdgeInsets.all(mobile ? 16 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle(
                    icon: Icons.workspace_premium_outlined,
                    title: 'Customer freight summary',
                  ),
                  for (final customer in figures.consignors)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: mobile ? 4 : 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              customer.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            inr(customer.freight ?? 0),
                            style: const TextStyle(
                              color: AppColors.plum,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
          SizedBox(height: gap2),
          _BreakdownCard(
            title: 'Vehicle utilization',
            icon: Icons.local_shipping_outlined,
            items: [
              for (final v in figures.vehicles) (v.name, '${v.lrs} trips'),
            ],
          ),
        ],
      ),
    );
  }
}

/// Writes the Tally file, for which it gets every LR first.
class _TallyButton extends ConsumerStatefulWidget {
  const _TallyButton();

  @override
  ConsumerState<_TallyButton> createState() => _TallyButtonState();
}

class _TallyButtonState extends ConsumerState<_TallyButton> {
  bool _busy = false;

  Future<void> _export() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ExportService.exportTally(
        await ref.read(lrsForExportProvider)(null),
      );
      messenger.showSnackBar(
        const SnackBar(content: Text('Tally-format file generated')),
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not export: ${friendlyErrorMessage(e)}'),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppButton(
    label: 'Tally export',
    icon: Icons.file_download_outlined,
    kind: BtnKind.soft,
    small: true,
    loading: _busy,
    onPressed: _busy ? null : _export,
  );
}

class _AccountsTab extends ConsumerWidget {
  final LrFigures figures;
  const _AccountsTab({required this.figures});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mobile = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    final pad = AppSpacing.page(context);
    final gap = mobile ? 8.0 : 24.0;
    // The MIS export carries accounts-owned billing / payment fields, so it's
    // limited to the accounts desk + super admins (and blocked server-side) —
    // operators and regional admins don't see it.
    final canViewMis = ref.watch(currentUserProvider)?.canViewAccounts ?? false;
    // This tab is only built when canViewAmounts is true, so the per-field
    // perms alone are the right gate here (no extra AND needed).
    final canT =
        ref.watch(currentUserProvider)?.canViewTransporterRate ?? false;
    final canMargin =
        ref.watch(currentUserProvider)?.canViewVistarMargin ?? false;
    final misRange = ref.watch(_misRangeProvider);
    final misRegion = ref.watch(_misRegionProvider);
    final misCreator = ref.watch(_misCreatorProvider);
    final misSent = ref.watch(_misSentProvider);
    final misSpecial = ref.watch(_misSpecialProvider);
    final plRegion = ref.watch(_plRegionProvider);
    final plMonth = ref.watch(_plMonthProvider);
    final plYear = ref.watch(_plYearProvider);
    final plRange = ref.watch(_plRangeProvider);
    final plNowYear = financialYearStart(ref.watch(reportsTodayProvider));
    final plYears = [for (var y = plNowYear; y >= plNowYear - 3; y--) y];
    // The MIS filter options: the regions and the people the LRs are from.
    final misRegions = {
      for (final r
          in ref.watch(lrRegionsProvider).valueOrNull ??
              const <({String id, String name})>[])
        r.id: r.name,
    };
    final misCreators = {for (final c in figures.creators) c.id: c.name};
    return SingleChildScrollView(
      padding: EdgeInsets.all(pad),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _StatRow(
            items: [
              if (canT) ('Advance Received', inr(figures.advanceReceived ?? 0)),
              if (canT) ('Pending Freight', inr(figures.pendingFreight ?? 0)),
              // Over all time, like the two beside it; it used to say MTD.
              if (canMargin) ('Margin (total)', inr(figures.vistarMargin ?? 0)),
            ],
          ),
          // The Tally ledger export is built client-side from freight amounts,
          // so the whole card is hidden without VIEW_TRANSPORTER_RATE.
          if (canT) ...[
            SizedBox(height: gap),
            AppCard(
              padding: EdgeInsets.all(mobile ? 16 : 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionTitle(
                    icon: Icons.book_outlined,
                    title: 'Customer ledger',
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Export per-customer freight ledger for accounting.',
                          style: const TextStyle(
                            color: AppColors.slate,
                            fontSize: AppType.body,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      const _TallyButton(),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (canViewMis)
            Padding(
              padding: EdgeInsets.only(top: gap),
              child: AppCard(
                padding: EdgeInsets.all(mobile ? 16 : 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionTitle(
                      icon: Icons.table_view_outlined,
                      title: 'MIS report',
                    ),
                    Text(
                      misRange == null
                          ? 'Download the Transport Business Tracker MIS (Excel) — '
                                'all LRs with billing, payment and POD details.'
                          : 'MIS (Excel) for ${formatDate(misRange.start)} – '
                                '${formatDate(misRange.end)} — billing, payment '
                                'and POD details.',
                      style: const TextStyle(
                        color: AppColors.slate,
                        fontSize: AppType.body,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () async {
                            final now = DateTime.now();
                            final picked = await showDateRangePicker(
                              context: context,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(now.year + 1, 12, 31),
                              initialDateRange: misRange,
                              helpText: 'MIS date range',
                              saveText: 'Apply',
                            );
                            if (picked != null) {
                              ref.read(_misRangeProvider.notifier).state =
                                  picked;
                            }
                          },
                          icon: const Icon(Icons.date_range_outlined, size: 16),
                          label: Text(
                            misRange == null
                                ? 'All dates'
                                : '${formatDate(misRange.start)} – '
                                      '${formatDate(misRange.end)}',
                          ),
                        ),
                        if (misRange != null)
                          TextButton(
                            onPressed: () =>
                                ref.read(_misRangeProvider.notifier).state =
                                    null,
                            child: const Text('Clear'),
                          ),
                        if (misRegions.isNotEmpty)
                          SizedBox(
                            width: 170,
                            child: SearchableField<String>(
                              value: misRegion,
                              options: misRegions.keys.toList()
                                ..sort(
                                  (a, b) =>
                                      misRegions[a]!.compareTo(misRegions[b]!),
                                ),
                              labelOf: (id) => misRegions[id] ?? id,
                              hintText: 'All regions',
                              dialogTitle: 'Region',
                              clearable: true,
                              onChanged: (v) =>
                                  ref.read(_misRegionProvider.notifier).state =
                                      v,
                            ),
                          ),
                        if (misCreators.isNotEmpty)
                          SizedBox(
                            width: 200,
                            child: SearchableField<String>(
                              value: misCreator,
                              options: misCreators.keys.toList()
                                ..sort(
                                  (a, b) => misCreators[a]!.compareTo(
                                    misCreators[b]!,
                                  ),
                                ),
                              labelOf: (id) => misCreators[id] ?? id,
                              hintText: 'All creators',
                              dialogTitle: 'Created by',
                              clearable: true,
                              onChanged: (v) =>
                                  ref.read(_misCreatorProvider.notifier).state =
                                      v,
                            ),
                          ),
                        // Payment-stage filter. Clearing it (the ✕) returns to
                        // "All LRs" — the default, unchanged download.
                        SizedBox(
                          width: 190,
                          child: SearchableField<bool>(
                            value: misSent,
                            options: const [true, false],
                            labelOf: (v) =>
                                v ? 'Sent for advance' : 'Not yet sent',
                            hintText: 'All LRs',
                            dialogTitle: 'Payment stage',
                            clearable: true,
                            onChanged: (v) =>
                                ref.read(_misSentProvider.notifier).state = v,
                          ),
                        ),
                        FilterChip(
                          avatar: const Icon(Icons.star_rounded, size: 16),
                          label: const Text('Special vehicles only'),
                          selected: misSpecial,
                          onSelected: (v) =>
                              ref.read(_misSpecialProvider.notifier).state = v,
                        ),
                        AppButton(
                          label: 'Download MIS (Excel)',
                          icon: Icons.download_outlined,
                          kind: BtnKind.primary,
                          small: true,
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final range = ref.read(_misRangeProvider);
                            try {
                              final bytes = await ref
                                  .read(reportsRepositoryProvider)
                                  .misXlsx(
                                    from: range?.start
                                        .toIso8601String()
                                        .substring(0, 10),
                                    to: range?.end.toIso8601String().substring(
                                      0,
                                      10,
                                    ),
                                    regionId: ref.read(_misRegionProvider),
                                    createdBy: ref.read(_misCreatorProvider),
                                    sentForPayment: ref.read(_misSentProvider),
                                    special: ref.read(_misSpecialProvider),
                                  );
                              await ExportService.shareBytes(
                                bytes,
                                'Transport_MIS_${ExportService.stamp()}.xlsx',
                              );
                              messenger.showSnackBar(
                                const SnackBar(
                                  content: Text('MIS Excel generated'),
                                ),
                              );
                            } catch (e) {
                              messenger.showSnackBar(
                                errorSnackBar('Could not generate MIS: $e'),
                              );
                            }
                          },
                        ),
                        // The reverse trip: fill the Accounts-owned columns in
                        // the downloaded sheet and push them back in.
                        AppButton(
                          label: 'Upload updated MIS',
                          icon: Icons.upload_file_outlined,
                          kind: BtnKind.soft,
                          small: true,
                          onPressed: () => _uploadMis(context, ref),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Fill in Balance Paid Date, Vistar Bill No and Vistar '
                      'Bill Date in the downloaded sheet and upload it back — '
                      'those three columns are saved against each LR (matched '
                      'on LR No) and appear in every later download. Blank '
                      'cells are left untouched, and every other column in the '
                      'sheet is read-only.',
                      style: TextStyle(
                        color: AppColors.slate.withValues(alpha: 0.85),
                        fontSize: AppType.small,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (canViewMis)
            Padding(
              padding: EdgeInsets.only(top: gap),
              child: AppCard(
                padding: EdgeInsets.all(mobile ? 16 : 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SectionTitle(
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'Profit & Loss (Transport)',
                    ),
                    Text(
                      plRange != null
                          ? 'Profit & Loss (Excel) for '
                                '${formatDate(plRange.start)} – ${formatDate(plRange.end)} — '
                                'sales, transport cost, gross & net profit per customer'
                                '${plRange.start.month != plRange.end.month || plRange.start.year != plRange.end.year ? ', plus a detailed sheet for each month in the range.' : '.'}'
                          : plMonth == null
                          ? 'Download Profit & Loss (Excel) for the financial year '
                                'Apr $plYear – Mar ${plYear + 1} — sales, transport cost, '
                                'gross & net profit per customer, a monthly summary, and '
                                'a separate detailed sheet for each month.'
                          : 'Profit & Loss (Excel) for ${_plMonthName(plMonth)} '
                                '${_plMonthYear(plYear, plMonth)} — '
                                'sales, transport cost, gross & net profit per customer.',
                      style: const TextStyle(
                        color: AppColors.slate,
                        fontSize: AppType.body,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Includes only LRs whose advance or full payment has been '
                      'marked paid — so the figures reflect realised business.',
                      style: TextStyle(
                        color: AppColors.slate.withValues(alpha: 0.85),
                        fontSize: AppType.small,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        // Custom inclusive date range — overrides Year/Month
                        // when set (e.g. 15 May – 15 Jun).
                        OutlinedButton.icon(
                          onPressed: () async {
                            final now = DateTime.now();
                            final picked = await showDateRangePicker(
                              context: context,
                              firstDate: DateTime(2020),
                              lastDate: DateTime(now.year + 1, 12, 31),
                              initialDateRange: plRange,
                              helpText: 'P&L date range',
                              saveText: 'Apply',
                            );
                            if (picked != null) {
                              ref.read(_plRangeProvider.notifier).state =
                                  picked;
                            }
                          },
                          icon: const Icon(Icons.date_range_outlined, size: 16),
                          label: Text(
                            plRange == null
                                ? 'Custom range'
                                : '${formatDate(plRange.start)} – '
                                      '${formatDate(plRange.end)}',
                          ),
                        ),
                        if (plRange != null)
                          TextButton(
                            onPressed: () =>
                                ref.read(_plRangeProvider.notifier).state =
                                    null,
                            child: const Text('Clear'),
                          ),
                        // Year / Month are ignored while a custom range is set.
                        if (plRange == null) ...[
                          SizedBox(
                            width: 140,
                            child: SearchableField<int>(
                              value: plYear,
                              options: plYears,
                              labelOf: (y) =>
                                  '$y–${'${(y + 1) % 100}'.padLeft(2, '0')}',
                              hintText: 'Financial year',
                              dialogTitle: 'Financial year',
                              onChanged: (v) {
                                if (v != null) {
                                  ref.read(_plYearProvider.notifier).state = v;
                                }
                              },
                            ),
                          ),
                          SizedBox(
                            width: 180,
                            child: SearchableField<int>(
                              value: plMonth,
                              options: const [
                                1,
                                2,
                                3,
                                4,
                                5,
                                6,
                                7,
                                8,
                                9,
                                10,
                                11,
                                12,
                              ],
                              labelOf: (m) =>
                                  '${_plMonthName(m)} '
                                  '${_plMonthYear(plYear, m)}',
                              hintText: 'Full year (FY)',
                              dialogTitle: 'Month',
                              clearable: true,
                              onChanged: (v) =>
                                  ref.read(_plMonthProvider.notifier).state = v,
                            ),
                          ),
                        ],
                        if (misRegions.isNotEmpty)
                          SizedBox(
                            width: 170,
                            child: SearchableField<String>(
                              value: plRegion,
                              options: misRegions.keys.toList()
                                ..sort(
                                  (a, b) =>
                                      misRegions[a]!.compareTo(misRegions[b]!),
                                ),
                              labelOf: (id) => misRegions[id] ?? id,
                              hintText: 'All regions',
                              dialogTitle: 'Region',
                              clearable: true,
                              onChanged: (v) =>
                                  ref.read(_plRegionProvider.notifier).state =
                                      v,
                            ),
                          ),
                        AppButton(
                          label: 'Download P&L (Excel)',
                          icon: Icons.download_outlined,
                          kind: BtnKind.primary,
                          small: true,
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final range = ref.read(_plRangeProvider);
                            final m = ref.read(_plMonthProvider);
                            final y = ref.read(_plYearProvider);
                            String ymd(DateTime d) =>
                                d.toIso8601String().substring(0, 10);
                            try {
                              final bytes = await ref
                                  .read(reportsRepositoryProvider)
                                  .profitLossXlsx(
                                    regionId: ref.read(_plRegionProvider),
                                    // A custom range wins; else month/year.
                                    from: range != null
                                        ? ymd(range.start)
                                        : null,
                                    to: range != null ? ymd(range.end) : null,
                                    month: range == null && m != null
                                        ? '${_plMonthYear(y, m)}-'
                                              '${m.toString().padLeft(2, '0')}'
                                        : null,
                                    year: range == null && m == null
                                        ? '$y'
                                        : null,
                                  );
                              await ExportService.shareBytes(
                                bytes,
                                'Profit_Loss_${ExportService.stamp()}.xlsx',
                              );
                              messenger.showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Profit & Loss Excel generated',
                                  ),
                                ),
                              );
                            } catch (e) {
                              messenger.showSnackBar(
                                errorSnackBar('Could not generate P&L: $e'),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Picks a filled-in MIS workbook and pushes its Accounts-owned columns back
  /// into the app. Two server round-trips: a dry run that parses and diffs
  /// without writing (shown as a confirmation preview, so nobody commits a
  /// mis-edited sheet blind), then the real write once the user approves.
  Future<void> _uploadMis(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx'],
      // Bytes, not a path: web has no filesystem path, and the file is posted
      // straight through rather than kept.
      withData: true,
      dialogTitle: 'Select the filled-in MIS workbook',
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      messenger.showSnackBar(
        errorSnackBar('Could not read that file — try again.'),
      );
      return;
    }

    final repo = ref.read(reportsRepositoryProvider);
    final MisImportResult preview;
    try {
      preview = await repo.importMisXlsx(
        bytes: bytes,
        filename: file.name,
        dryRun: true,
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not read the MIS: ${friendlyErrorMessage(e)}'),
      );
      return;
    }
    if (!context.mounted) return;

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => _MisImportDialog(result: preview, filename: file.name),
    );
    if (confirmed != true || !context.mounted) return;

    // The write is sequential server-side and can run for a while on a big
    // sheet, so block the UI with a spinner rather than leaving the button
    // looking idle.
    showAppDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AppDialog(
        content: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            SizedBox(width: 16),
            Expanded(child: Text('Saving MIS updates…')),
          ],
        ),
      ),
    );

    MisImportResult? applied;
    Object? failure;
    try {
      applied = await repo.importMisXlsx(bytes: bytes, filename: file.name);
    } catch (e) {
      failure = e;
    }
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // close the spinner

    if (failure != null) {
      messenger.showSnackBar(
        errorSnackBar('MIS upload failed: ${friendlyErrorMessage(failure)}'),
      );
      return;
    }

    // Pull the LRs back down so the Accounts list (and the next MIS download)
    // shows the values that were just written.
    // The pages that ask the server themselves have to ask again.
    if (ref.exists(lrPagesProvider)) {
      unawaited(ref.read(lrPagesProvider.notifier).refresh(force: true));
    }
    ref.invalidate(recentLrsProvider);
    ref.invalidate(dashboardSummaryProvider);
    if (ref.exists(accountsPagesProvider)) {
      unawaited(ref.read(accountsPagesProvider.notifier).refresh(force: true));
    }
    ref.invalidate(lrFiguresProvider);
    ref.invalidate(paymentsSummaryProvider);
    if (!context.mounted) return;
    await showAppDialog<void>(
      context: context,
      builder: (ctx) => _MisImportDialog(result: applied!, filename: file.name),
    );
  }
}

/// Renders a MIS import summary. Doubles as the pre-write confirmation (when
/// `result.dryRun`, with Cancel / Apply actions) and the post-write receipt,
/// since the server returns the same shape for both.
class _MisImportDialog extends StatelessWidget {
  final MisImportResult result;
  final String filename;

  const _MisImportDialog({required this.result, required this.filename});

  @override
  Widget build(BuildContext context) {
    final dry = result.dryRun;
    final nothingToDo = !result.hasWork;
    return AppDialog(
      title: Text(dry ? 'Review MIS updates' : 'MIS upload complete'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                filename,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: AppType.body,
                ),
              ),
              const SizedBox(height: 8),
              _stat(
                dry ? 'LRs to update' : 'LRs updated',
                result.updatedCount,
                AppColors.plum,
              ),
              _stat(
                'Rows read from the sheet',
                result.rowsRead,
                AppColors.slate,
              ),
              _stat(
                'Already up to date',
                result.unchangedCount,
                AppColors.slate,
              ),
              if (result.notFoundCount > 0)
                _stat('LR No not found', result.notFoundCount, Colors.orange),
              if (result.errorCount > 0)
                _stat('Rows with problems', result.errorCount, Colors.red),
              if (result.ignoredColumns.isNotEmpty) ...[
                const SizedBox(height: 8),
                _note(
                  'Ignored (you do not have permission to change these): '
                  '${result.ignoredColumns.join(', ')}.',
                  Colors.orange,
                ),
              ],
              if (nothingToDo) ...[
                const SizedBox(height: 8),
                _note(
                  result.rowsWithValues == 0
                      ? 'None of the editable columns had a value in them, so '
                            'there is nothing to save.'
                      : 'Every value in the sheet already matches what is '
                            'stored, so there is nothing to save.',
                  AppColors.slate,
                ),
              ],
              if (result.updated.isNotEmpty)
                _rowList(
                  dry ? 'Will change' : 'Changed',
                  result.updated,
                  (r) => r.changes.map((c) => c.summary).join('  ·  '),
                  result.updatedCount,
                ),
              if (result.notFound.isNotEmpty)
                _rowList(
                  'No such LR (skipped)',
                  result.notFound,
                  (_) =>
                      'not in your LRs — check the LR No, or it may belong '
                      'to another region',
                  result.notFoundCount,
                ),
              if (result.errors.isNotEmpty)
                _rowList(
                  'Problems (skipped)',
                  result.errors,
                  (r) => r.message ?? '',
                  result.errorCount,
                ),
            ],
          ),
        ),
      ),
      actions: [
        if (dry && !nothingToDo) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              'Save ${result.updatedCount} '
              '${result.updatedCount == 1 ? 'LR' : 'LRs'}',
            ),
          ),
        ] else
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Close'),
          ),
      ],
    );
  }

  static Widget _stat(String label, int value, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(fontSize: AppType.body)),
        ),
        Text(
          '$value',
          style: TextStyle(
            fontSize: AppType.body,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    ),
  );

  static Widget _note(String text, Color color) => Text(
    text,
    style: TextStyle(fontSize: AppType.small, color: color),
  );

  /// A collapsed list of affected rows. Only the first 200 of each kind come
  /// back from the server, so say so when the count runs past what's shown.
  static Widget _rowList(
    String title,
    List<MisImportRow> rows,
    String Function(MisImportRow) detail,
    int total,
  ) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Theme(
        data: ThemeData(dividerColor: Colors.transparent),
        child: ExpansionTile(
          title: Text(
            '$title ($total)',
            style: const TextStyle(
              fontSize: AppType.body,
              fontWeight: FontWeight.w700,
            ),
          ),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final r = rows[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      'Row ${r.row} · ${r.lrNo} — ${detail(r)}',
                      style: const TextStyle(fontSize: AppType.small),
                    ),
                  );
                },
              ),
            ),
            if (total > rows.length)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '…and ${total - rows.length} more',
                  style: const TextStyle(
                    fontSize: AppType.small,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final List<(String, String)> items;
  const _StatRow({required this.items});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final mobile = c.maxWidth < Breakpoints.phone;
        // Fit all items in one row on mobile too (compact stat tiles).
        final cols = items.length;
        final spacing = mobile ? 8.0 : 16.0;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final s in items)
              SizedBox(
                width: (c.maxWidth - spacing * (cols - 1)) / cols,
                child: AppCard(
                  padding: EdgeInsets.all(mobile ? 8 : 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        s.$1,
                        maxLines: mobile ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.slate,
                          fontWeight: FontWeight.w700,
                          fontSize: AppType.small,
                        ),
                      ),
                      SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          s.$2,
                          style: TextStyle(
                            color: AppColors.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: mobile ? AppType.title : AppType.display,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _BreakdownCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<(String, String)> items;

  const _BreakdownCard({
    required this.title,
    required this.icon,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final mobile = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    return AppCard(
      padding: EdgeInsets.all(mobile ? 16 : 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionTitle(icon: icon, title: title),
          for (final item in items)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.plum.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      item.$2,
                      style: const TextStyle(
                        color: AppColors.plum,
                        fontWeight: FontWeight.w800,
                        fontSize: AppType.small,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _fileStamp(DateTime d) =>
    '${d.year}${d.month.toString().padLeft(2, '0')}'
    '${d.day.toString().padLeft(2, '0')}';

/// Result of [_ExportRangeDialog] — a wrapper so a null [range] ("All dates")
/// stays distinguishable from a cancelled dialog.
class _ExportRangeChoice {
  final DateTimeRange? range;
  const _ExportRangeChoice(this.range);
}

/// Date-range chooser shown before the Reports "Download Excel" export.
class _ExportRangeDialog extends ConsumerStatefulWidget {
  final DateTimeRange? initialRange;

  /// True when the server builds the sheet (the MIS). It decides its own rows,
  /// so nothing is counted beforehand and Download is never refused.
  final bool serverSide;

  const _ExportRangeDialog({this.initialRange, this.serverSide = false});

  @override
  ConsumerState<_ExportRangeDialog> createState() => _ExportRangeDialogState();
}

class _ExportRangeDialogState extends ConsumerState<_ExportRangeDialog> {
  DateTimeRange? _range;

  @override
  void initState() {
    super.initState();
    _range = widget.initialRange;
  }

  Future<void> _pick() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _range,
      helpText: 'Export date range',
      saveText: 'Apply',
    );
    if (picked != null) setState(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    final counts = widget.serverSide
        ? null
        : ref.watch(exportCountProvider(_range));
    final count = counts?.valueOrNull;
    return AppDialog(
      title: const Text('Download Excel'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Pick a date range, or export every LR.',
            style: TextStyle(color: AppColors.slate, fontSize: AppType.body),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: _pick,
                icon: const Icon(Icons.date_range_outlined, size: 16),
                label: Text(
                  _range == null
                      ? 'All dates'
                      : '${formatDate(_range!.start)} – '
                            '${formatDate(_range!.end)}',
                ),
              ),
              if (_range != null)
                TextButton(
                  onPressed: () => setState(() => _range = null),
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            counts == null || counts.hasError
                ? (_range == null
                      ? 'Every LR in the selected scope will be exported.'
                      : 'Every LR dispatched in this range will be exported.')
                : count == null
                ? 'Counting the LRs…'
                : '${count.inRange} of ${count.all} LRs will be exported.',
            style: const TextStyle(
              color: AppColors.slate,
              fontSize: AppType.small,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: count?.inRange != 0
              ? () => Navigator.pop(context, _ExportRangeChoice(_range))
              : null,
          child: const Text('Download'),
        ),
      ],
    );
  }
}
