import '../../../shared/widgets/loading_shimmer.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/app_button.dart';
import '../../lr/providers/lr_providers.dart';
import '../../shell/widgets/app_topbar.dart';
import '../data/fleet_filter.dart';
import '../data/tracking_repository.dart';
import '../data/trip_history.dart';
import '../providers/tracking_providers.dart';
import '../widgets/fleet_filters.dart';
import '../widgets/fleet_view.dart';
import '../widgets/tracking_common.dart';
import '../widgets/tracking_tabs.dart';
import '../widgets/trip_history_view.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';

/// Tracking home: a live fleet map of everything on the road, and a searchable
/// history of finished trips. Both tabs open the same per-LR trail screen at
/// /tracking/lr/:id.
class LiveTrackingScreen extends ConsumerStatefulWidget {
  const LiveTrackingScreen({super.key});

  @override
  ConsumerState<LiveTrackingScreen> createState() => _LiveTrackingScreenState();
}

class _LiveTrackingScreenState extends ConsumerState<LiveTrackingScreen> {
  Timer? _auto;

  /// History is built lazily and then kept mounted, so the map keeps its camera
  /// and the history list its scroll position when the user switches back and
  /// forth. Without this the IndexedStack would load the LR list on first paint
  /// even for users who never open the tab.
  bool _historyMounted = false;

  /// In-flight flag for the Refresh button, so a tap gives feedback immediately
  /// and can't be double-fired.
  bool _refreshing = false;

  /// When the fleet list last arrived, shown as "Updated … ago" so the
  /// manager knows how fresh the map is.
  DateTime? _updatedAt;

  /// Re-paints the "Updated … ago" text between refreshes.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    ref.listenManual<AsyncValue<List<FleetVehicle>>>(activeVehiclesProvider, (
      _,
      next,
    ) {
      if (next.hasValue && !next.isLoading) {
        _updatedAt = DateTime.now();
        if (mounted) setState(() {});
      }
    }, fireImmediately: true);
    // Light auto-refresh so the fleet map stays current without user action.
    // History is a static record, so it is left alone. Skipped while the app
    // or browser tab is in the background, so a forgotten tab costs nothing.
    _auto = Timer.periodic(const Duration(seconds: 60), (_) {
      if (!mounted) return;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) return;
      if (ref.read(trackingTabProvider) == TrackingTab.active) {
        ref.invalidate(activeVehiclesProvider);
      }
    });
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && _updatedAt != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _auto?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  String _subtitle(TrackingTab tab, AsyncValue<List<FleetVehicle>> active) {
    if (tab != TrackingTab.active) return tab.subtitle;
    final at = _updatedAt;
    if (at == null) return 'Loading vehicles…';
    return 'Updated ${relTime(at)} · refreshes every minute';
  }

  Future<void> _refresh(TrackingTab tab) async {
    if (tab == TrackingTab.active) {
      ref.invalidate(activeVehiclesProvider);
      return;
    }
    setState(() => _refreshing = true);
    try {
      // From an older server history comes out of the full LR list instead.
      await Future.wait([
        ref.refresh(tripServerHistoryProvider.future),
        ref.read(lrListProvider.notifier).refreshIfLoaded(),
      ]);
    } catch (_) {
      // The History tab shows its own error with a Retry.
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _selectTab(TrackingTab tab) {
    if (tab == TrackingTab.history && !_historyMounted) {
      setState(() => _historyMounted = true);
    }
    ref.read(trackingTabProvider.notifier).state = tab;
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(trackingTabProvider);
    final active = ref.watch(activeVehiclesProvider);
    final narrow = MediaQuery.sizeOf(context).width < Breakpoints.phone;
    final busy = _refreshing || (tab == TrackingTab.active && active.isLoading);
    final historyCount = _historyMounted
        ? ref.watch(tripHistoryProvider).valueOrNull?.length
        : null;

    final tabs = TrackingTabs(
      selected: tab,
      onChanged: _selectTab,
      // Live trips only — a month-old trip nobody closed is not "active".
      activeCount: active.whenOrNull(
        data: (v) => fleetScopeCounts(v, null)[FleetScope.live],
      ),
      historyCount: historyCount,
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          AppTopbar(
            title: 'Live Tracking',
            subtitle: narrow && tab == TrackingTab.active
                ? null
                : _subtitle(tab, active),
            // The tab switch rides in the header row rather than a band of its
            // own, so the map keeps that vertical space. AppTopbar stacks its
            // actions under the title below 900 px, so both still fit there.
            actions: [
              if (narrow)
                // Phones: the tabs on the left and, in the space beside them,
                // when the list last arrived; tapping it refreshes. That line
                // no longer needs a row of its own under the title.
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // Loose: the tabs keep their own width, and scroll only
                    // if the pill leaves them too little.
                    Flexible(child: tabs),
                    const SizedBox(width: 8),
                    _RefreshPill(
                      label: tab == TrackingTab.active && _updatedAt != null
                          ? relTime(_updatedAt!)
                          : 'Refresh',
                      busy: busy,
                      onPressed: () => _refresh(tab),
                    ),
                  ],
                )
              else ...[
                tabs,
                AppButton(
                  label: 'Refresh',
                  icon: Icons.refresh_outlined,
                  kind: BtnKind.ghost,
                  small: true,
                  loading: busy,
                  onPressed: _refreshing ? null : () => _refresh(tab),
                ),
              ],
            ],
          ),
          Expanded(
            child: IndexedStack(
              index: tab.index,
              sizing: StackFit.expand,
              children: [
                const _ActivePanel(),
                if (_historyMounted)
                  const TripHistoryView()
                else
                  const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActivePanel extends ConsumerWidget {
  const _ActivePanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(activeVehiclesProvider)
        .when(
          loading: () => const MapPageSkeleton(),
          error: (e, _) => TrackingErrorBox(
            message: 'Could not load tracking.\n${friendlyErrorMessage(e)}',
            onRetry: () => ref.invalidate(activeVehiclesProvider),
          ),
          data: (vehicles) {
            final filter = ref.watch(fleetFilterProvider);
            final shown = filterFleet(vehicles, filter);
            return Column(
              children: [
                FleetFilters(all: vehicles),
                Expanded(
                  // Keyed on scope + region so the map re-fits to what is now
                  // shown; the 60 s refresh and typing keep the camera.
                  child: FleetView(
                    key: ValueKey('${filter.scope}|${filter.region}'),
                    vehicles: shown,
                    empty: _emptyFor(ref, filter),
                  ),
                ),
              ],
            );
          },
        );
  }

  Widget _emptyFor(WidgetRef ref, FleetFilter filter) {
    void reset() =>
        ref.read(fleetFilterProvider.notifier).state = const FleetFilter();
    if (filter.query.trim().isNotEmpty || filter.region != null) {
      return TrackingEmptyState(
        icon: Icons.search_off_outlined,
        title: 'No matching trips',
        message: 'Nothing in "${filter.scope.label}" matches this search.',
        actionLabel: 'Clear filters',
        onAction: reset,
      );
    }
    return switch (filter.scope) {
      FleetScope.live => const TrackingEmptyState(
        icon: Icons.local_shipping_outlined,
        title: 'No vehicles on the road',
        message:
            'Only trips with a location in the last 24 h (or started today) '
            'show here. Older ones are under "No signal 24h+"; finished trips '
            'are on the History tab.',
      ),
      FleetScope.halted => const TrackingEmptyState(
        icon: Icons.check_circle_outline,
        title: 'No vehicle halted',
        message:
            'No running trip has stood in one place for $haltAlertHours hours '
            'or more (1 hour for a special vehicle). Trucks waiting at their '
            'destination are not counted.',
      ),
      FleetScope.late => const TrackingEmptyState(
        icon: Icons.check_circle_outline,
        title: 'Nobody running late',
        message:
            'No running trip is expected more than an hour after its plan. '
            'The estimate needs a recent location and the route\'s destination.',
      ),
      FleetScope.special => const TrackingEmptyState(
        icon: Icons.star_border_rounded,
        title: 'No special vehicle running',
        message:
            'Mark an LR as "Special vehicle" when you create it to watch the '
            'trip closely here.',
      ),
      FleetScope.noSignal => const TrackingEmptyState(
        icon: Icons.check_circle_outline,
        title: 'Nothing stale',
        message: 'Every running trip has reported in the last 24 h.',
      ),
      FleetScope.consentPending => const TrackingEmptyState(
        icon: Icons.verified_user_outlined,
        title: 'No consent pending',
        message: 'Every running trip\'s driver has answered the SIM consent.',
      ),
      FleetScope.all => const TrackingEmptyState(
        icon: Icons.local_shipping_outlined,
        title: 'No trips running',
        message:
            'Tracking starts when an LR is created for a driver whose SIM '
            'consent is approved. Finished trips are on the History tab.',
      ),
    };
  }
}

/// "⟳ 2 min ago": when the fleet last arrived, and a tap refreshes it.
class _RefreshPill extends StatelessWidget {
  final String label;
  final bool busy;
  final VoidCallback onPressed;
  const _RefreshPill({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Refresh',
      child: TextButton.icon(
        onPressed: busy ? null : onPressed,
        style: TextButton.styleFrom(
          foregroundColor: AppColors.plum,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: const StadiumBorder(side: BorderSide(color: AppColors.line)),
        ),
        icon: busy
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh_outlined, size: 16),
        label: Text(
          label,
          style: const TextStyle(
            fontSize: AppType.small,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
