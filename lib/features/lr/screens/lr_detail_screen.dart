import '../../../shared/widgets/popup.dart';
import 'package:flutter/material.dart';
import '../../../shared/widgets/loading_shimmer.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/nav_items.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/file_opener.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/mime_types.dart';
import '../../../shared/models/attachment.dart';
import '../../../shared/models/lr_models.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import '../../../shared/widgets/pills.dart';
import '../../../shared/widgets/section_title.dart';
import '../../auth/providers/auth_provider.dart';
import '../../masters/widgets/master_actions.dart';
import '../../shell/widgets/app_topbar.dart';
import '../providers/lr_providers.dart';
import '../utils/lr_summary_text.dart';
import '../widgets/balance_request.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

class LrDetailScreen extends ConsumerWidget {
  final String id;

  /// The page that opened this LR (`?from=`), so Back returns there.
  final String? from;
  const LrDetailScreen({super.key, required this.id, this.from});

  String get _back => backPath(from, '/lrs');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncLr = ref.watch(lrDetailProvider(id));
    final user = ref.watch(currentUserProvider);
    final canEdit = user?.canEditLr ?? false;
    final canDelete = user?.canDeleteLr ?? false;
    // Once sent to Accounts for payment, an LR is edited by the super admin
    // alone; the server answers LR_EDIT_LOCKED to everyone else.
    final isSuperAdmin = user?.canEditLrDetails ?? false;
    // The ops user who creates/manages LRs is the one who sends it to Accounts.
    final canSend =
        (user?.canCreateLr ?? false) ||
        (user?.canEditLr ?? false) ||
        (user?.canAdmin ?? false);
    // Visibility perms (migration 072): redact the freight/amount rows and the
    // Vistar-margin box for users who lack the corresponding perm.
    final canViewTransporterRate = user?.canViewTransporterRate ?? false;
    final canViewVistarMargin = user?.canViewVistarMargin ?? false;

    return asyncLr.when(
      loading: () => const Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            AppTopbar(title: 'LR Detail'),
            Expanded(child: PageSkeleton(shape: SkeletonShape.detail)),
          ],
        ),
      ),
      error: (e, _) => Scaffold(
        backgroundColor: Colors.transparent,
        body: Column(
          children: [
            const AppTopbar(title: 'LR Detail'),
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.error_outline,
                      size: 48,
                      color: AppColors.slate,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      MasterActions.messageFor(e),
                      style: const TextStyle(color: AppColors.slate),
                    ),
                    const SizedBox(height: 16),
                    AppButton(
                      label: 'Back',
                      kind: BtnKind.ghost,
                      onPressed: () => context.go(_back),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      data: (lr) {
        // Operators may only open their own LRs. The list is already filtered;
        // this blocks deep-linking to a peer's LR by id. (Server-side scoping is
        // still required to make this airtight.)
        if ((user?.isOperator ?? false) && lr.enteredBy != user!.id) {
          return _accessDenied(context);
        }
        return _buildLoaded(
          context,
          ref,
          lr,
          canEdit,
          canDelete,
          canSend,
          canViewTransporterRate,
          canViewVistarMargin,
          isSuperAdmin,
        );
      },
    );
  }

  Widget _accessDenied(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          const AppTopbar(title: 'LR Detail'),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_outline,
                    size: 48,
                    color: AppColors.slate,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    "You don't have access to this Lorry Receipt.",
                    style: TextStyle(color: AppColors.slate),
                  ),
                  const SizedBox(height: 16),
                  AppButton(
                    label: 'Back',
                    kind: BtnKind.ghost,
                    onPressed: () => context.go(_back),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Desktop and tablet: every action as a button. Phones: Back, the main
  /// money step (or Track and Print when there is none) and a "More" menu
  /// for the rest, instead of three rows of buttons above the LR.
  List<Widget> _actionBar(BuildContext context, List<_LrAction> all) {
    final back = AppButton(
      label: 'Back',
      kind: BtnKind.ghost,
      icon: Icons.arrow_back_outlined,
      onPressed: () => context.go(_back),
    );
    Widget button(_LrAction a) => AppButton(
      label: a.label,
      icon: a.icon,
      kind: a.kind,
      onPressed: a.onPressed,
    );
    if (MediaQuery.sizeOf(context).width >= Breakpoints.phone) {
      return [back, for (final a in all) button(a)];
    }
    final main = all.where((a) => a.main).toList();
    final shown = main.isNotEmpty
        ? main.take(1).toList()
        : all.where((a) => a.label == 'Track' || a.label == 'Print').toList();
    final rest = all.where((a) => !shown.contains(a)).toList();
    return [
      Tooltip(
        message: 'Back',
        child: IconButton.outlined(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: () => context.go(_back),
          icon: const Icon(Icons.arrow_back_outlined, color: AppColors.plum),
        ),
      ),
      for (final a in shown) button(a),
      if (rest.isNotEmpty)
        PopupMenuButton<_LrAction>(
          tooltip: 'More actions',
          onSelected: (a) => a.onPressed(),
          position: PopupMenuPosition.under,
          itemBuilder: (_) => [
            for (final a in rest)
              PopupMenuItem(
                value: a,
                height: 48,
                child: Row(
                  children: [
                    Icon(
                      a.icon,
                      size: 20,
                      color: a.kind == BtnKind.danger
                          ? AppColors.danger
                          : AppColors.plum,
                    ),
                    const SizedBox(width: 16),
                    Text(
                      a.label,
                      style: TextStyle(
                        color: a.kind == BtnKind.danger
                            ? AppColors.danger
                            : AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: AppColors.plum.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'More',
                  style: TextStyle(
                    color: AppColors.plum,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(width: 4),
                Icon(Icons.expand_more, color: AppColors.plum, size: 20),
              ],
            ),
          ),
        ),
    ];
  }

  Widget _buildLoaded(
    BuildContext context,
    WidgetRef ref,
    LorryReceipt lr,
    bool canEdit,
    bool canDelete,
    bool canSend,
    bool canViewTransporterRate,
    bool canViewVistarMargin,
    bool isSuperAdmin,
  ) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          AppTopbar(
            title: lr.number,
            subtitle: '${formatDate(lr.date)} · ${lr.status.label}',
            actions: _actionBar(context, [
              _LrAction(
                'Track',
                Icons.my_location_outlined,
                () => context.go('/tracking/lr/${lr.id}'),
              ),
              _LrAction(
                'Copy',
                Icons.content_copy_outlined,
                () => _copyDetails(
                  context,
                  lr,
                  canViewTransporterRate: canViewTransporterRate,
                  canViewVistarMargin: canViewVistarMargin,
                ),
              ),
              // Hidden when there is nowhere to go (Delivered / Cancelled for a
              // non-admin) rather than opening an empty dialog.
              if (canEdit &&
                  lr.status.nextStatuses(admin: _statusAdmin(ref)).isNotEmpty)
                _LrAction(
                  'Status',
                  Icons.flag_outlined,
                  () => _changeStatus(context, ref, lr),
                ),
              // Once an LR is sent to Accounts for payment it is locked — no
              // more edits or deletes (status changes are still allowed so the
              // LR can be progressed/delivered). Only the super admin may still
              // edit it.
              if (canEdit && (!lr.sentForPayment || isSuperAdmin))
                _LrAction(
                  'Edit',
                  Icons.edit_outlined,
                  () => context.go('/lrs/${lr.id}/edit'),
                ),
              if (canDelete && !lr.sentForPayment)
                _LrAction(
                  'Delete',
                  Icons.delete_outline,
                  () => _delete(context, ref, lr),
                  kind: BtnKind.danger,
                ),
              if (canSend && !lr.sentForPayment)
                _LrAction(
                  'Send for Payment',
                  Icons.forward_to_inbox_outlined,
                  () => _sendForPayment(context, ref, lr),
                  kind: BtnKind.primary,
                  main: true,
                ),
              // After the advance is paid: request the balance with the POD,
              // or replace the POD of a request already made.
              if (canSend && lr.canRequestBalance)
                _LrAction(
                  lr.isBalanceRequested ? 'Replace POD' : 'Request Balance',
                  Icons.request_quote_outlined,
                  () => showBalanceRequestDialog(context, ref, lr),
                  kind: lr.isBalanceRequested ? BtnKind.soft : BtnKind.primary,
                  main: !lr.isBalanceRequested,
                ),
              // Print is available as soon as the LR is saved/created — it no
              // longer waits for the LR to be sent to Accounts for payment.
              _LrAction(
                'Print',
                Icons.print_outlined,
                () => context.go('/lrs/${lr.id}/print'),
              ),
            ]),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final wide = c.maxWidth >= 1000;
                final mobile = c.maxWidth < Breakpoints.phone;
                final left = _LeftColumn(lr: lr, mobile: mobile);
                final right = _RightColumn(
                  lr: lr,
                  mobile: mobile,
                  canViewTransporterRate: canViewTransporterRate,
                  canViewVistarMargin: canViewVistarMargin,
                );
                // Flutter web paints text into a canvas, so without this the
                // page is a picture as far as the browser is concerned: nothing
                // on it can be selected, let alone copied. A dispatcher needing
                // one GST number had to retype it. Covers the whole body rather
                // than individual fields so a selection can span cards — copying
                // the consignee block in one drag is the common case.
                return FadeIn(
                  child: SelectionArea(
                    child: SingleChildScrollView(
                      padding: AppSpacing.pageInsets(context),
                      child: wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: left),
                                const SizedBox(width: 24),
                                Expanded(flex: 2, child: right),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                left,
                                SizedBox(height: mobile ? 16 : 24),
                                right,
                              ],
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Copies the whole LR as plain text, honouring the SAME rate permissions the
  /// Freight card does — see buildLrSummaryText. The client is holding figures
  /// this user may not be allowed to see, so "copy everything" would leak them
  /// into a clipboard and from there into a chat.
  Future<void> _copyDetails(
    BuildContext context,
    LorryReceipt lr, {
    required bool canViewTransporterRate,
    required bool canViewVistarMargin,
  }) async {
    final text = buildLrSummaryText(
      lr,
      includeTransporterRate: canViewTransporterRate,
      includeVistarMargin: canViewVistarMargin,
    );
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    messenger.showSnackBar(
      SnackBar(
        content: Text('${lr.number} copied to clipboard'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// The server's admin override for status moves is ADMIN_ACCESS alone
  /// (lrController.transition).
  bool _statusAdmin(WidgetRef ref) =>
      ref.read(currentUserProvider)?.can('ADMIN_ACCESS') ?? false;

  Future<void> _changeStatus(
    BuildContext context,
    WidgetRef ref,
    LorryReceipt lr,
  ) async {
    final options = lr.status.nextStatuses(admin: _statusAdmin(ref));
    final next = await showAppDialog<LrStatus>(
      context: context,
      builder: (ctx) => SimpleDialog(
        titlePadding: EdgeInsets.zero,
        title: const PopupHeader(
          icon: Icons.flag_outlined,
          title: Text('Change status'),
        ),
        children: [
          for (final s in options)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, s),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    StatusPill(status: s),
                    const SizedBox(width: 8),
                    Flexible(child: Text('Mark as ${s.label}')),
                  ],
                ),
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, 4),
            child: Text(
              'Automatic: In Transit once the truck is 10 km past the origin; '
              'Delivered when the POD is uploaded.',
              style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
            ),
          ),
        ],
      ),
    );
    if (next == null || !context.mounted) return;

    String? reason;
    if (next == LrStatus.cancelled) {
      reason = await _promptReason(context);
      // After the prompt await the widget may have been popped — bail before
      // touching ref / context or Flutter throws
      // "element._lifecycleState == _ElementLifecycle.active is not true".
      if (reason == null || !context.mounted) return;
    }

    try {
      await ref
          .read(lrListProvider.notifier)
          .changeStatus(lr.id, next, reason: reason);
      // The widget may have been disposed while the mutation was in flight
      // (route pop, tab switch, auth 401 → refresh replay). Using `ref` or
      // `context` on a disposed widget throws the framework assertions we
      // otherwise see on the LR list page.
      if (!context.mounted) return;
      ref.invalidate(lrDetailProvider(lr.id));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Status updated to ${next.label}')),
      );
    } catch (e) {
      if (context.mounted) MasterActions.showError(context, e);
    }
  }

  Future<void> _sendForPayment(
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
      // See _changeStatus above — the widget can go away while the request
      // is in flight (auth refresh, route pop) and ref.invalidate on a
      // disposed WidgetRef throws the framework assertion visible on the
      // LR list page after a save-and-navigate cycle.
      if (!context.mounted) return;
      ref.invalidate(lrDetailProvider(lr.id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sent to Accounts for payment')),
      );
    } catch (e) {
      if (context.mounted) MasterActions.showError(context, e);
    }
  }

  Future<String?> _promptReason(BuildContext context) async {
    // Disposed in the finally: showDialog's future completes only after the
    // route is gone, so the controller is no longer attached to any TextField.
    final ctrl = TextEditingController();
    try {
      return await showAppDialog<String>(
        context: context,
        builder: (ctx) => AppDialog(
          title: const Text('Cancellation reason'),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Why is this LR cancelled?',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () {
                final v = ctrl.text.trim();
                if (v.isEmpty) return;
                Navigator.pop(ctx, v);
              },
              child: const Text('Confirm Cancel'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _delete(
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
      if (context.mounted) context.go('/lrs');
    } catch (e) {
      if (context.mounted) MasterActions.showError(context, e);
    }
  }
}

class _LeftColumn extends StatelessWidget {
  final LorryReceipt lr;
  final bool mobile;
  const _LeftColumn({required this.lr, this.mobile = false});

  @override
  Widget build(BuildContext context) {
    final cardPad = EdgeInsets.all(mobile ? 16 : 24);
    final gap = SizedBox(height: mobile ? 16 : 24);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: cardPad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionHeader(
                icon: Icons.swap_horiz_outlined,
                title: 'Parties',
                mobile: mobile,
              ),
              _KeyValueGrid(
                items: [
                  if (lr.customerName.isNotEmpty) ('Customer', lr.customerName),
                  if (lr.shippingNo.isNotEmpty) ('Shipping No', lr.shippingNo),
                  ('Consignor', lr.consignor.name),
                  ('GST', lr.consignor.gst),
                  ('Address', lr.consignor.address),
                  ('Consignee', lr.consignee.name),
                  ('GST', lr.consignee.gst),
                  ('Delivery', lr.consignee.location),
                  if (lr.isTwoPoint) ...[
                    ('2nd Consignee', lr.secondConsignee!.name),
                    (
                      '2nd Delivery',
                      lr.secondToCity.isNotEmpty
                          ? lr.secondToCity
                          : lr.secondConsignee!.location,
                    ),
                  ],
                ],
                mobile: mobile,
              ),
            ],
          ),
        ),
        gap,
        AppCard(
          padding: cardPad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionHeader(
                icon: Icons.inventory_2_outlined,
                title: 'Invoice & Goods',
                mobile: mobile,
              ),
              if (lr.items.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No invoice items',
                    style: TextStyle(color: AppColors.slate),
                  ),
                ),
              for (final item in lr.items) _ItemRow(item: item, mobile: mobile),
            ],
          ),
        ),
        if (lr.attachments.isNotEmpty) ...[
          gap,
          AppCard(
            padding: cardPad,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionHeader(
                  icon: Icons.attach_file_outlined,
                  // Not invoices only any more: the balance request's POD is
                  // an attachment too (labelled on its tile).
                  title: 'Attachments (${lr.attachments.length})',
                  mobile: mobile,
                ),
                for (final a in lr.attachments)
                  _AttachmentTile(lrId: lr.id, attachment: a),
              ],
            ),
          ),
        ],
        gap,
        AppCard(
          padding: cardPad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionHeader(
                icon: Icons.local_shipping_outlined,
                title: 'Vehicle & Route',
                mobile: mobile,
              ),
              _KeyValueGrid(
                items: [
                  ('Vehicle', '${lr.vehicle.number} · ${lr.vehicle.type}'),
                  (
                    'Driver',
                    lr.tripDriverMobile.isEmpty
                        ? lr.tripDriverName
                        : '${lr.tripDriverName} (${lr.tripDriverMobile})',
                  ),
                  ('Capacity', lr.vehicle.capacity),
                  ('Route', lr.route),
                  ('Transporter', lr.transporter.name),
                ],
                mobile: mobile,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RightColumn extends StatelessWidget {
  final LorryReceipt lr;
  final bool mobile;
  final bool canViewTransporterRate;
  final bool canViewVistarMargin;
  const _RightColumn({
    required this.lr,
    this.mobile = false,
    this.canViewTransporterRate = false,
    this.canViewVistarMargin = false,
  });

  /// Shows whether this LR has been sent to Accounts for payment.
  Widget _paymentSentChip() {
    final sent = lr.sentForPayment;
    final color = sent ? AppColors.ok : AppColors.slate;
    final label = sent
        ? (lr.sentForPaymentAt != null
              ? 'Sent for payment · ${formatDate(lr.sentForPaymentAt!)}'
              : 'Sent for payment')
        : 'Not yet sent to Accounts';
    final icon = sent
        ? Icons.check_circle_outline
        : Icons.schedule_send_outlined;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: AppType.small,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cardPad = EdgeInsets.all(mobile ? 16 : 24);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: cardPad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionHeader(
                icon: Icons.flag_outlined,
                title: 'Status',
                mobile: mobile,
              ),
              Row(
                children: [
                  StatusPill(status: lr.status),
                  const SizedBox(width: 8),
                  PayPill(pay: lr.payType),
                  if (lr.isSpecialVehicle) ...[
                    const SizedBox(width: 8),
                    const SpecialVehiclePill(),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              _paymentSentChip(),
              const SizedBox(height: 16),
              _KeyValueGrid(
                items: [
                  ('Delivery Type', lr.deliveryType.label),
                  for (final (i, e) in lr.ewbs.indexed)
                    (
                      lr.ewbs.length == 1 ? 'EWB' : 'EWB ${i + 1}',
                      e.expiry == null
                          ? e.number
                          : '${e.number}\nExpires ${formatDate(e.expiry!)}',
                    ),
                ],
                mobile: mobile,
              ),
            ],
          ),
        ),
        SizedBox(height: mobile ? 16 : 24),
        AppCard(
          padding: cardPad,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionHeader(
                icon: Icons.calculate_outlined,
                title: 'Freight',
                mobile: mobile,
              ),
              _FreightRow(
                label: 'Freight',
                value: lr.freight.freight,
                hidden: !canViewTransporterRate,
              ),
              _FreightRow(
                label: 'Door Delivery',
                value: lr.freight.doorDelivery,
                hidden: !canViewTransporterRate,
              ),
              _FreightRow(
                label: 'Handling',
                value: lr.freight.handling,
                hidden: !canViewTransporterRate,
              ),
              _FreightRow(
                label: 'Insurance',
                value: lr.freight.insurance,
                hidden: !canViewTransporterRate,
              ),
              _FreightRow(
                label: 'Additional Freight Charges',
                value: lr.freight.additionalFreight,
                hidden: !canViewTransporterRate,
              ),
              _FreightRow(
                label: 'Halting Charge',
                value: lr.freight.haltingCharge,
                hidden: !canViewTransporterRate,
              ),
              if (lr.freight.detentionCharges > 0)
                _FreightRow(
                  label: 'Detention Charges',
                  value: lr.freight.detentionCharges,
                  hidden: !canViewTransporterRate,
                ),
              const Divider(),
              _FreightRow(
                label: 'Total',
                value: lr.freight.transporterTotal,
                emphasis: true,
                hidden: !canViewTransporterRate,
              ),
              _FreightRow(
                label: 'Advance (${pctText(lr.freight.advancePercent)}%)',
                value: lr.freight.advance,
                hidden: !canViewTransporterRate,
              ),
              _FreightRow(
                label: 'Balance (after POD)',
                value: lr.freight.transporterBalance,
                emphasis: true,
                color: AppColors.danger,
                hidden: !canViewTransporterRate,
              ),
              const SizedBox(height: 16),
              Container(
                padding: EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColors.plum, AppColors.plumDark],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text(
                        'Vistar Margin',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontWeight: FontWeight.w700,
                          fontSize: AppType.body,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          canViewVistarMargin
                              ? inr(lr.freight.vistarMargin)
                              : '—',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: AppType.title,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              _KeyValueGrid(
                items: [
                  if (canViewTransporterRate)
                    ('Mathadi', inr(lr.freight.mathadi)),
                  if (lr.freight.advancePaidBy.isNotEmpty)
                    ('Advance Paid By', lr.freight.advancePaidBy),
                  if (lr.freight.tripLeadUserName.isNotEmpty ||
                      lr.freight.tripLeadBy.isNotEmpty)
                    (
                      'Trip Lead By',
                      lr.freight.tripLeadUserName.isNotEmpty
                          ? lr.freight.tripLeadUserName
                          : lr.freight.tripLeadBy,
                    ),
                ],
                mobile: mobile,
              ),
              // Client incentive charges (separate from transporter freight):
              // client total → driver share (paid with balance) + Vistar margin.
              if (canViewTransporterRate &&
                  lr.freight.clientIncentiveTotal > 0) ...[
                const SizedBox(height: 16),
                _SectionHeader(
                  icon: Icons.volunteer_activism_outlined,
                  title: 'Incentive Charges (from Client)',
                  mobile: mobile,
                ),
                if (lr.freight.expressCharges > 0) ...[
                  _FreightRow(
                    label: 'Express — Client',
                    value: lr.freight.expressCharges,
                  ),
                  _FreightRow(
                    label: 'Express — Driver',
                    value: lr.freight.expressChargesDriverShare,
                  ),
                  if (canViewVistarMargin)
                    _FreightRow(
                      label: 'Express — Vistar Margin',
                      value: lr.freight.expressChargesVistarMargin,
                    ),
                ],
                if (lr.freight.extraPointDelivery > 0) ...[
                  _FreightRow(
                    label: 'Extra Point — Client',
                    value: lr.freight.extraPointDelivery,
                  ),
                  _FreightRow(
                    label: 'Extra Point — Driver',
                    value: lr.freight.extraPointDeliveryDriverShare,
                  ),
                  if (canViewVistarMargin)
                    _FreightRow(
                      label: 'Extra Point — Vistar Margin',
                      value: lr.freight.extraPointDeliveryVistarMargin,
                    ),
                ],
                const Divider(),
                _FreightRow(
                  label: 'Driver Incentive (paid with balance)',
                  value: lr.freight.driverIncentiveTotal,
                  emphasis: true,
                  color: AppColors.ok,
                ),
                if (canViewVistarMargin)
                  _FreightRow(
                    label: 'Vistar Incentive Margin',
                    value: lr.freight.incentiveVistarMargin,
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// Compact section header; on mobile shrinks the icon badge and title.
class _SectionHeader extends StatelessWidget implements CardHeading {
  final IconData icon;
  final String title;
  final bool mobile;
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.mobile = false,
  });

  @override
  Widget build(BuildContext context) {
    if (!mobile) return SectionTitle(icon: icon, title: title);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: AppColors.plum.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 16, color: AppColors.plum),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: AppType.body,
                fontWeight: FontWeight.w800,
                color: AppColors.ink,
                letterSpacing: -0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyValueGrid extends StatelessWidget {
  final List<(String, String)> items;
  final bool mobile;
  const _KeyValueGrid({required this.items, this.mobile = false});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        // More columns as the card widens (about 220 px each), so a wide
        // monitor shows the whole LR without scrolling.
        final cols = c.maxWidth >= 900
            ? 4
            : c.maxWidth >= 660
            ? 3
            : c.maxWidth >= 440
            ? 2
            : 1;
        return Wrap(
          spacing: 16,
          runSpacing: mobile ? 8 : 16,
          children: [
            for (final item in items)
              SizedBox(
                width: (c.maxWidth - 16 * (cols - 1)) / cols,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$1,
                      style: const TextStyle(
                        color: AppColors.slate,
                        fontSize: AppType.small,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.$2,
                      style: TextStyle(
                        color: AppColors.ink,
                        fontWeight: FontWeight.w600,
                        fontSize: AppType.body,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ItemRow extends StatelessWidget {
  final InvoiceItem item;
  final bool mobile;
  const _ItemRow({required this.item, this.mobile = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.all(mobile ? 8 : 16),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.invoiceNo,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                formatDate(item.invoiceDate),
                style: const TextStyle(
                  color: AppColors.slate,
                  fontSize: AppType.small,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.partDescription,
            style: const TextStyle(
              color: AppColors.slate,
              fontSize: AppType.body,
            ),
          ),
          SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            children: [
              _miniInfo('Packages', '${item.packages} ${item.packageType}'),
              _miniInfo('Qty', '${item.quantity}'),
              _miniInfo('Weight', '${item.weight.toStringAsFixed(0)} kg'),
              _miniInfo('Value', inr(item.grossValue)),
              _miniInfo('ASN', item.asn),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniInfo(String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label: ',
          style: const TextStyle(
            color: AppColors.slate,
            fontSize: AppType.small,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.ink,
            fontWeight: FontWeight.w700,
            fontSize: AppType.small,
          ),
        ),
      ],
    );
  }
}

class _FreightRow extends StatelessWidget {
  final String label;
  final double value;
  final bool emphasis;
  final Color? color;
  // When true the amount is redacted to an em-dash (no VIEW_TRANSPORTER_RATE).
  final bool hidden;

  const _FreightRow({
    required this.label,
    required this.value,
    this.emphasis = false,
    this.color,
    this.hidden = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: AppColors.slate,
                fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600,
                fontSize: AppType.body,
              ),
            ),
          ),
          Text(
            hidden ? '—' : inr(value),
            style: TextStyle(
              color: color ?? AppColors.ink,
              fontWeight: emphasis ? FontWeight.w800 : FontWeight.w700,
              fontSize: AppType.body,
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentTile extends ConsumerStatefulWidget {
  final String lrId;
  final Attachment attachment;
  const _AttachmentTile({required this.lrId, required this.attachment});

  @override
  ConsumerState<_AttachmentTile> createState() => _AttachmentTileState();
}

class _AttachmentTileState extends ConsumerState<_AttachmentTile> {
  bool _loading = false;

  Future<void> _view() async {
    setState(() => _loading = true);
    try {
      final a = widget.attachment;
      final bytes = await ref
          .read(lrRepositoryProvider)
          .downloadAttachmentBytes(widget.lrId, a.id);
      openFileInBrowser(bytes, a.mimeType ?? mimeForName(a.name), a.name);
    } catch (e) {
      if (mounted) MasterActions.showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attachment;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.insert_drive_file_outlined,
            size: 20,
            color: AppColors.plum,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  (a.attachmentType ?? '').toUpperCase() == 'POD'
                      ? 'POD · ${a.name}'
                      : a.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: AppType.body,
                  ),
                ),
                Text(
                  '${a.sizeLabel} · ${formatDate(a.uploadedAt)}',
                  style: const TextStyle(
                    color: AppColors.slate,
                    fontSize: AppType.small,
                  ),
                ),
              ],
            ),
          ),
          _loading
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : TextButton.icon(
                  onPressed: _view,
                  icon: const Icon(Icons.visibility_outlined, size: 16),
                  label: const Text('View'),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.plum,
                    visualDensity: VisualDensity.compact,
                  ),
                ),
        ],
      ),
    );
  }
}

/// One action of the LR page: a button on wide screens, maybe a menu item on
/// phones. [main] marks the step a phone keeps as a button.
class _LrAction {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final BtnKind kind;
  final bool main;
  const _LrAction(
    this.label,
    this.icon,
    this.onPressed, {
    this.kind = BtnKind.soft,
    this.main = false,
  });
}
