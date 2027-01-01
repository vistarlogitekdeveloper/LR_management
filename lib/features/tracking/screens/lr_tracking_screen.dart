import '../../../shared/widgets/loading_shimmer.dart';
import '../../../shared/widgets/popup.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../../shared/widgets/app_message.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../shell/widgets/app_topbar.dart';
import '../../../shared/widgets/app_button.dart';
import '../../../shared/widgets/app_card.dart';
import '../../../shared/widgets/pills.dart';
import '../../../shared/widgets/section_title.dart';
import '../../auth/providers/auth_provider.dart';
import '../../lr/providers/lr_providers.dart';
import '../data/route_planner.dart';
import '../data/tracking_action.dart';
import '../data/tracking_repository.dart';
import '../data/trip_eta.dart';
import '../data/trip_replay.dart';
import '../providers/tracking_providers.dart';
import '../widgets/change_driver_dialog.dart';
import '../widgets/driver_history.dart';
import '../widgets/halt_widgets.dart';
import '../widgets/halt_timeline.dart';
import '../widgets/eta_line.dart';
import '../widgets/tracking_common.dart'
    show ConsentBadge, consentLabel, relTime;
import '../../../core/theme/app_type.dart';
import '../../../core/theme/glass.dart';

/// A trip that can still send fixes: anything but none, STOPPED or ENDED.
bool _tripLive(String? state) {
  final s = (state ?? '').toUpperCase();
  return s.isNotEmpty && s != 'STOPPED' && s != 'ENDED';
}

/// Individual LR trail + SIM consent controls.
class LrTrackingScreen extends ConsumerStatefulWidget {
  final String id;
  const LrTrackingScreen({super.key, required this.id});

  @override
  ConsumerState<LrTrackingScreen> createState() => _LrTrackingScreenState();
}

class _LrTrackingScreenState extends ConsumerState<LrTrackingScreen> {
  bool _rechecking = false;
  bool _starting = false;
  bool _sharing = false;
  bool _stopping = false;
  Timer? _autoRefresh;

  @override
  void initState() {
    super.initState();
    // SIM fixes land only every ~15-20 min, so poll the backend on a gentle
    // cadence — each load re-ingests the latest fix from SCT — so the map keeps
    // itself current without the user pressing Refresh.
    // Only while a trip is live: with no trip, a stopped / ended one, or an
    // error on screen, nothing new can arrive and each load costs a provider
    // round-trip on the server.
    _autoRefresh = Timer.periodic(const Duration(seconds: 90), (_) {
      if (!mounted) return;
      final t = ref.read(lrTrackingProvider(widget.id)).valueOrNull;
      if (t == null || !_tripLive(t.trackingState)) return;
      ref.invalidate(lrTrackingProvider(widget.id));
    });
  }

  @override
  void dispose() {
    _autoRefresh?.cancel();
    super.dispose();
  }

  Future<void> _recheck() async {
    setState(() => _rechecking = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final r = await ref
          .read(trackingRepositoryProvider)
          .recheckConsent(widget.id);
      // The screen may have been left while the provider was asked (it can
      // take a while); `ref` must not be used once it is gone.
      if (!mounted) return;
      ref.invalidate(lrTrackingProvider(widget.id));
      messenger.showSnackBar(SnackBar(content: Text(consentLabel(r.status))));
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not recheck consent: ${friendlyErrorMessage(e)}'),
      );
    } finally {
      if (mounted) setState(() => _rechecking = false);
    }
  }

  /// Owns the button's in-flight state for the whole interaction, including the
  /// operator's answer to a SIM clash and the second attempt after it. The
  /// attempt itself lives in [_attemptStart] deliberately: a `return _attempt…`
  /// from inside a try/finally would let the `finally` clear the spinner while
  /// the retry was still running.
  Future<void> _start() async {
    setState(() => _starting = true);
    try {
      await _attemptStart(takeover: false);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _attemptStart({required bool takeover}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(trackingRepositoryProvider)
          .startTracking(widget.id, takeover: takeover);
      if (!mounted) return;
      ref.invalidate(lrTrackingProvider(widget.id));
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            takeover
                ? 'Tracking moved to this LR — location appears as the driver pings in.'
                : 'Tracking started — location appears as the driver pings in.',
          ),
        ),
      );
    } catch (e) {
      // A blocked SIM is not a retryable error — the operator has to choose
      // between stopping the other LR and assigning the right driver — so it
      // gets a dialog it must answer, not a snackbar that slides away.
      //
      // `!takeover` bounds the recursion at exactly one retry: if the provider
      // still reports the SIM busy after we ended the blocking trip, that is a
      // real failure to show, not something to ask about again.
      final api = asApiException(e);
      if (!takeover && api != null && api.isSimBusy && mounted) {
        final agreed = await _showSimBusyDialog(api);
        if (agreed == true) return _attemptStart(takeover: true);
        return;
      }
      // A missing driver / mobile is master data, not a transient failure, and
      // it is fixed on a different screen. A snackbar slides away before the
      // operator has read which of the three things is wrong, so this gets a
      // dialog that names the fix and offers the way there.
      if (api != null && api.isTrackingPrecondition && mounted) {
        await _showCannotTrackDialog(api);
        return;
      }
      messenger.showSnackBar(errorSnackBar(friendlyErrorMessage(e)));
    }
  }

  /// Explains the clash and offers the one action that resolves it in-app:
  /// stop the trip that currently owns the driver's phone and start fresh here.
  /// Returns true only if the operator explicitly chose that.
  /// Explains why this LR cannot be tracked yet and offers the way to fix it.
  ///
  /// The server's own message is shown verbatim — it already distinguishes "no
  /// driver assigned" from "has no mobile number on file" from "invalid mobile
  /// (…)" — and the dialog adds the one thing the message cannot: the reason
  /// the driver's number matters at all, and a button that goes to the screen
  /// where it is fixed.
  Future<void> _showCannotTrackDialog(ApiException api) {
    return showAppDialog<void>(
      context: context,
      builder: (ctx) => AppDialog(
        icon: Icons.person_off_outlined,
        title: const Text('Can’t start tracking yet'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              api.message,
              style: const TextStyle(
                fontSize: AppType.body,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'SIM tracking follows the driver’s mobile number, so the LR '
              'needs a driver with a valid 10-digit number before a trip can '
              'start.',
              style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
            ),
          ],
        ),
        actions: [
          AppButton(
            label: 'Close',
            kind: BtnKind.ghost,
            small: true,
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          AppButton(
            // Sends them where the driver is actually set. The Drivers master
            // is the other possible destination, but assigning a driver to THIS
            // LR is the common case and the only one we can be sure about.
            label: api.isNoDriver ? 'Assign a driver' : 'Open LR',
            icon: Icons.edit_outlined,
            small: true,
            onPressed: () {
              Navigator.of(ctx).pop();
              context.go('/lrs/${widget.id}/edit');
            },
          ),
        ],
      ),
    );
  }

  Future<bool?> _showSimBusyDialog(ApiException api) {
    // Sent by the backend alongside the 409 so the prompt can name exactly what
    // would stop being tracked, rather than asking the operator to take it on
    // trust. Absent (or false) → offer no takeover, just the explanation.
    final details = api.details;
    final canTakeover = details is Map && details['can_takeover'] == true;
    final blocking = (details is Map && details['blocking_lrs'] is List)
        ? (details['blocking_lrs'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final blockingLabel = blocking.isEmpty
        ? 'the other LR'
        : blocking.join(', ');

    return showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        icon: Icons.sim_card_alert_outlined,
        title: const Text("Can't track this LR yet"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(api.message, style: const TextStyle(height: 1.45)),
            if (canTakeover) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.inputBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.line),
                ),
                child: Text(
                  'Stop tracking $blockingLabel and start fresh tracking for '
                  'this LR?\n\nThat LR will stop receiving new locations. Its '
                  'existing trail is kept.',
                  style: const TextStyle(
                    fontSize: AppType.body,
                    height: 1.45,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(canTakeover ? 'No, leave it' : 'Close'),
          ),
          if (canTakeover)
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Yes, track this LR'),
            ),
        ],
      ),
    );
  }

  /// The driver changed on the way: pick the new one; the server moves
  /// tracking to their phone and closes the handover halt. When the new phone
  /// is already on another truck's trip, the ordinary Start tracking flow takes
  /// over — it explains the clash and offers the takeover.
  Future<void> _changeDriver() async {
    final t = ref.read(lrTrackingProvider(widget.id)).valueOrNull;
    if (t == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final r = await showChangeDriverDialog(
      context,
      lrId: widget.id,
      currentDriverId: t.driverId,
      currentDriverName: t.driverName,
    );
    if (r == null || !mounted) return;
    ref.invalidate(lrTrackingProvider(widget.id));
    ref.invalidate(activeVehiclesProvider);
    // The LR's driver and version changed: an LR screen opened next must not
    // show (or save over) the old ones.
    ref.invalidate(lrDetailProvider(widget.id));
    unawaited(ref.read(lrListProvider.notifier).reloadOne(widget.id));
    messenger.showSnackBar(
      SnackBar(content: Text(r.summary), duration: const Duration(seconds: 8)),
    );
    if (r.simBusy) await _start();
  }

  /// "Stop tracking": asks first, because it ends the trip (and frees the
  /// driver's SIM). It can be restarted from the same panel afterwards.
  Future<void> _stop() async {
    final agreed = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('Stop tracking?'),
        content: const Text(
          'Location updates and halt alerts for this LR will stop. '
          'You can restart tracking later from this screen.',
        ),
        actions: [
          AppButton(
            label: 'Cancel',
            kind: BtnKind.ghost,
            small: true,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          AppButton(
            label: 'Stop tracking',
            icon: Icons.stop_outlined,
            kind: BtnKind.danger,
            small: true,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;
    setState(() => _stopping = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final others = await ref
          .read(trackingRepositoryProvider)
          .stopTracking(widget.id);
      if (!mounted) return;
      ref.invalidate(lrTrackingProvider(widget.id));
      ref.invalidate(activeVehiclesProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            others > 0
                ? 'Tracking stopped for this LR. The truck is still tracked '
                      'for $others other LR${others == 1 ? '' : 's'} on it.'
                : 'Tracking stopped.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar('Could not stop tracking: ${friendlyErrorMessage(e)}'),
      );
    } finally {
      if (mounted) setState(() => _stopping = false);
    }
  }

  Future<void> _share() async {
    setState(() => _sharing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      // Reuse the link the backend already cached (returned on /route) when we
      // have it; otherwise ask the backend to generate one now.
      final cached = ref
          .read(lrTrackingProvider(widget.id))
          .asData
          ?.value
          .publicLink;
      final link = (cached != null && cached.isNotEmpty)
          ? cached
          : await ref.read(trackingRepositoryProvider).publicLink(widget.id);
      if (link.isEmpty) throw 'No link returned';
      if (!mounted) return;
      await _showShareDialog(link);
    } catch (e) {
      messenger.showSnackBar(
        errorSnackBar(
          'Could not create the share link: ${friendlyErrorMessage(e)}',
        ),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _showShareDialog(String link) {
    return showAppDialog(
      context: context,
      builder: (ctx) => AppDialog(
        title: const Text('Live tracking link'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Anyone with this link can watch the truck live — no login needed. '
              'Share it with the customer or consignee.',
              style: TextStyle(fontSize: AppType.body, color: AppColors.slate),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.inputBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.line),
              ),
              child: SelectableText(
                link,
                style: const TextStyle(
                  fontSize: AppType.small,
                  color: AppColors.ink,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              Navigator.pop(ctx);
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('Link copied')));
            },
            icon: const Icon(Icons.copy_outlined, size: 16),
            label: const Text('Copy link'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(lrTrackingProvider(widget.id));
    // Reloading in the background (auto-refresh / manual) while data is shown.
    final refreshing = async.isLoading && async.hasValue;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          AppTopbar(
            title: 'Track LR',
            subtitle: async.asData?.value.lrNumber,
            actions: [
              if (refreshing)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Updating…',
                        style: TextStyle(
                          fontSize: AppType.small,
                          color: AppColors.slate,
                        ),
                      ),
                    ],
                  ),
                ),
              AppButton(
                label: 'All vehicles',
                icon: Icons.arrow_back_outlined,
                kind: BtnKind.ghost,
                small: true,
                onPressed: () => context.go('/tracking'),
              ),
              AppButton(
                label: 'Refresh',
                icon: Icons.refresh_outlined,
                kind: BtnKind.ghost,
                small: true,
                onPressed: () => ref.invalidate(lrTrackingProvider(widget.id)),
              ),
            ],
          ),
          Expanded(
            // Keep the map/panel on screen during background reloads instead of
            // flashing a spinner (fixes only change every ~15-20 min).
            child: async.when(
              skipLoadingOnReload: true,
              skipLoadingOnRefresh: true,
              loading: () => const MapPageSkeleton(),
              error: (e, _) => Center(
                child: Text(
                  'Could not load tracking.\n${friendlyErrorMessage(e)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.slate),
                ),
              ),
              data: (t) => _Body(
                t: t,
                rechecking: _rechecking,
                onRecheck: _recheck,
                starting: _starting,
                onStart: _start,
                sharing: _sharing,
                onShare: _share,
                stopping: _stopping,
                onStop: _stop,
                onChangeDriver: _changeDriver,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  final LrTracking t;
  final bool rechecking;
  final VoidCallback onRecheck;
  final bool starting;
  final VoidCallback onStart;
  final bool sharing;
  final VoidCallback onShare;
  final bool stopping;
  final VoidCallback onStop;
  final VoidCallback onChangeDriver;
  const _Body({
    required this.t,
    required this.rechecking,
    required this.onRecheck,
    required this.starting,
    required this.onStart,
    required this.sharing,
    required this.onShare,
    required this.stopping,
    required this.onStop,
    required this.onChangeDriver,
  });

  @override
  Widget build(BuildContext context) {
    final map = _ReplayableTrailMap(t: t);
    final panel = _Panel(
      t: t,
      rechecking: rechecking,
      onRecheck: onRecheck,
      starting: starting,
      onStart: onStart,
      sharing: sharing,
      onShare: onShare,
      stopping: stopping,
      onStop: onStop,
      onChangeDriver: onChangeDriver,
    );

    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 1000) {
          return Row(
            children: [
              Expanded(child: map),
              Container(width: 1, color: AppColors.line),
              SizedBox(
                width: 360,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: panel,
                ),
              ),
            ],
          );
        }
        return SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(height: 320, child: map),
              Padding(padding: const EdgeInsets.all(16), child: panel),
            ],
          ),
        );
      },
    );
  }
}

/// The trail map plus "Replay trip": plays the truck along its recorded
/// fixes with a time slider, the halts still marked on the map.
class _ReplayableTrailMap extends StatefulWidget {
  final LrTracking t;
  const _ReplayableTrailMap({required this.t});

  @override
  State<_ReplayableTrailMap> createState() => _ReplayableTrailMapState();
}

class _ReplayableTrailMapState extends State<_ReplayableTrailMap>
    with SingleTickerProviderStateMixin {
  /// A whole trip plays in 20 s, however long it took.
  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 20),
  );
  bool _on = false;

  List<TrackPoint> get _pts => replayable(
    widget.t.history.where((p) => _TrailMap._inRange(p.lat, p.lng)).toList(),
  );

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  void _start() {
    setState(() => _on = true);
    _play.forward(from: 0);
  }

  void _toggle() {
    if (_play.isAnimating) {
      _play.stop();
    } else {
      _play.forward(from: _play.value >= 1 ? 0 : _play.value);
    }
    setState(() {});
  }

  void _close() {
    _play.stop();
    setState(() => _on = false);
  }

  @override
  Widget build(BuildContext context) {
    final pts = _pts;
    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _play,
            builder: (context, _) => _TrailMap(
              t: widget.t,
              replay: _on ? replayAt(pts, _play.value) : null,
            ),
          ),
        ),
        if (pts.length >= 2 && !_on)
          Positioned(
            left: 8,
            bottom: 20,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: AppColors.plum),
              onPressed: _start,
              icon: const Icon(Icons.play_arrow_outlined, size: 20),
              label: const Text('Replay trip'),
            ),
          ),
        if (_on)
          Positioned(
            left: 8,
            right: 8,
            bottom: 16,
            child: AnimatedBuilder(
              animation: _play,
              builder: (context, _) {
                final f = replayAt(pts, _play.value);
                if (f == null) return const SizedBox.shrink();
                final place = (f.nearest.city ?? '').isNotEmpty
                    ? ' · ${f.nearest.city}'
                    : '';
                return Material(
                  color: AppColors.white,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: _play.isAnimating ? 'Pause' : 'Play',
                          onPressed: _toggle,
                          icon: Icon(
                            _play.isAnimating
                                ? Icons.pause_outlined
                                : Icons.play_arrow_outlined,
                            color: AppColors.plum,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(left: 16),
                                child: Text(
                                  '${formatDateTime(f.time)}$place',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: AppType.small,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 3,
                                  overlayShape: SliderComponentShape.noOverlay,
                                ),
                                child: Slider(
                                  value: _play.value,
                                  activeColor: AppColors.orange,
                                  onChanged: (v) {
                                    _play.stop();
                                    _play.value = v;
                                    setState(() {});
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close replay',
                          onPressed: _close,
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _TrailMap extends StatelessWidget {
  final LrTracking t;

  /// While replaying: where the truck was, and the trail up to then.
  final ReplayFrame? replay;
  const _TrailMap({required this.t, this.replay});

  static const routeBlue = Color(0xFF2563EB);

  // A coordinate is usable only if it's a real WGS-84 lat/lng and not the
  // null-island (0,0). Bad route masters can store out-of-range values (e.g.
  // projected metres); those must never reach flutter_map or it asserts.
  static bool _inRange(double lat, double lng) =>
      lat.abs() <= 90 && lng.abs() <= 180 && !(lat == 0 && lng == 0);

  static LatLng? _coord(double? a, double? b) =>
      (a != null && b != null && _inRange(a, b)) ? LatLng(a, b) : null;

  // Hover label for the truck: reg number, the reverse-geocoded place name of
  // the latest fix (city, else address, else coords), and how long ago it was.
  static String _truckLabel(TrackPoint? p, LrTracking t) {
    final truck = (t.truckNumber ?? '').isNotEmpty ? t.truckNumber! : 'Vehicle';
    if (p == null) return truck;
    final where = (p.city != null && p.city!.isNotEmpty)
        ? p.city!
        : ((p.address != null && p.address!.isNotEmpty)
              ? p.address!
              : '${p.lat.toStringAsFixed(4)}, ${p.lng.toStringAsFixed(4)}');
    return '$truck\n$where\n${relTime(p.at)}';
  }

  @override
  Widget build(BuildContext context) {
    const india = LatLng(22.9734, 78.6569);

    final history = t.history
        .where((p) => _inRange(p.lat, p.lng))
        .map((p) => LatLng(p.lat, p.lng))
        .toList();
    final src = _coord(t.fromLat, t.fromLng);
    final dest = _coord(t.toLat, t.toLng);

    // Fastest + shortest road routes, computed server-side and delivered in the
    // tracking response (no browser routing dependency).
    final options = t.routeOptions;
    RouteOption? fastestOpt;
    RouteOption? shortestOpt;
    for (final o in options) {
      if (o.kind == 'fastest') fastestOpt = o;
      if (o.kind == 'shortest') shortestOpt = o;
    }
    final fastest = fastestOpt;
    final shortest = shortestOpt;
    // Remaining road route from the truck's current position → destination.
    final remaining = t.remainingRoute;

    // Fallback: a straight origin→destination line only when no road route
    // options came back (e.g. OSRM unreachable).
    List<LatLng> planned = const [];
    if (options.isEmpty && src != null && dest != null) planned = [src, dest];

    // The latest fix (for both the truck marker position and its hover label).
    final curFix =
        (t.current != null && _inRange(t.current!.lat, t.current!.lng))
        ? t.current
        : (t.history.isNotEmpty ? t.history.last : null);
    final cur = (curFix != null && _inRange(curFix.lat, curFix.lng))
        ? LatLng(curFix.lat, curFix.lng)
        : null;

    final all = <LatLng>[
      ...planned,
      for (final o in options) ...o.points,
      if (remaining != null) ...remaining.points,
      ...history,
      ?src,
      ?dest,
      ?cur,
    ];
    final hasAny = all.isNotEmpty;

    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: cur ?? (hasAny ? all.first : india),
            initialZoom: hasAny ? 9 : 5,
            initialCameraFit: all.length > 1
                ? CameraFit.bounds(
                    bounds: LatLngBounds.fromPoints(all),
                    padding: const EdgeInsets.all(48),
                  )
                : null,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.vistar.lr_management',
              // A tile that fails (dropped network, OSM throttling) shows as blank
              // instead of throwing: one scrolled off-screen while still loading has no
              // listener left, and its error reached telemetry as an app crash.
              tileProvider: NetworkTileProvider(silenceExceptions: true),
            ),
            // Direct line only when no road route is available — dashed blue so
            // it reads clearly as an approximation, not an actual road.
            if (planned.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: planned,
                    strokeWidth: 4,
                    color: routeBlue.withValues(alpha: 0.7),
                    pattern: StrokePattern.dashed(segments: const [12, 8]),
                  ),
                ],
              ),
            // Shortest route (amber) — drawn under the fastest, white casing.
            if (shortest != null && !identical(shortest, fastest))
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: shortest.points,
                    strokeWidth: 6,
                    color: AppColors.orange,
                    borderStrokeWidth: 3,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            // Fastest route (blue) with white casing for contrast on the map.
            if (fastest != null)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: fastest.points,
                    strokeWidth: 6,
                    color: routeBlue,
                    borderStrokeWidth: 3,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            // Remaining route from the truck to the destination — green, above
            // the planned routes so it stands out as "the way still to go".
            if (remaining != null && remaining.points.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: remaining.points,
                    strokeWidth: 5,
                    color: AppColors.ok,
                    borderStrokeWidth: 3,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            // Actual traveled trail — solid plum, on top of the planned routes.
            if (history.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: history,
                    strokeWidth: 5,
                    color: AppColors.plum,
                    borderStrokeWidth: 2,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            // Replay: the trail driven so far, in orange over the full trail.
            if (replay case final r? when r.driven.length > 1)
              PolylineLayer(
                polylines: [
                  Polyline(
                    points: r.driven,
                    strokeWidth: 6,
                    color: AppColors.orange,
                    borderStrokeWidth: 2,
                    borderColor: Colors.white,
                  ),
                ],
              ),
            MarkerLayer(
              markers: [
                if (src != null)
                  Marker(
                    point: src,
                    width: 30,
                    height: 30,
                    child: const _DotPin(color: AppColors.ok, label: 'S'),
                  ),
                if (dest != null)
                  Marker(
                    point: dest,
                    width: 30,
                    height: 30,
                    child: const _DotPin(color: AppColors.danger, label: 'D'),
                  ),
                // Where the driver changed.
                for (final c in t.driverChanges)
                  if (_coord(c.lat, c.lng) case final at?)
                    Marker(
                      point: at,
                      width: 30,
                      height: 30,
                      child: Tooltip(
                        message:
                            'Driver changed: ${c.fromName ?? '—'} → ${c.toName ?? '—'}'
                            '${(c.city ?? '').isNotEmpty ? ' at ${c.city}' : ''}',
                        child: const _HandoverPin(),
                      ),
                    ),
                // Every recorded halt, numbered like the Halts timeline.
                for (final (i, h) in t.halts.indexed)
                  if (_coord(h.lat, h.lng) case final at?)
                    Marker(
                      point: at,
                      width: 30,
                      height: 30,
                      child: Tooltip(
                        message:
                            'H${i + 1} · ${haltSummary(h)}'
                            '${h.acknowledged ? ' · ${h.ackReason?.label ?? 'acknowledged'}' : ''}',
                        child: HaltPin(index: i + 1, halt: h),
                      ),
                    ),
                if (replay case final r?)
                  Marker(
                    point: r.at,
                    width: 40,
                    height: 40,
                    child: Container(
                      decoration: BoxDecoration(
                        color: AppColors.orange,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: const [
                          BoxShadow(color: Color(0x40000000), blurRadius: 5),
                        ],
                      ),
                      child: const Icon(
                        Icons.local_shipping_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                if (cur != null && replay == null)
                  Marker(
                    point: cur,
                    width: 56,
                    height: 56,
                    child: Tooltip(
                      message: _truckLabel(curFix, t),
                      preferBelow: false,
                      textAlign: TextAlign.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.ink,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      textStyle: const TextStyle(
                        color: Colors.white,
                        fontSize: AppType.small,
                      ),
                      child: const _PulsingTruck(),
                    ),
                  ),
              ],
            ),
          ],
        ),
        const Positioned(
          bottom: 2,
          right: 2,
          child: ColoredBox(
            color: Color(0xCCFFFFFF),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text(
                '© OpenStreetMap',
                style: TextStyle(
                  fontSize: AppType.small,
                  color: AppColors.slate,
                ),
              ),
            ),
          ),
        ),
        if (fastest != null || remaining != null || history.length > 1)
          Positioned(
            top: 8,
            left: 8,
            child: _RouteLegend(
              fastest: fastest,
              shortest: (shortest != null && !identical(shortest, fastest))
                  ? shortest
                  : null,
              remaining: remaining,
              hasTrail: history.length > 1,
            ),
          ),
        if (!hasAny)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'No location fixes yet — the first fix appears once SIM consent is approved.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppColors.slate),
              ),
            ),
          ),
      ],
    );
  }
}

/// Compact map legend for the route options + traveled trail.
class _RouteLegend extends StatelessWidget {
  final RouteOption? fastest;
  final RouteOption? shortest;
  final RouteOption? remaining;
  final bool hasTrail;
  const _RouteLegend({
    this.fastest,
    this.shortest,
    this.remaining,
    this.hasTrail = false,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    final f = fastest;
    final s = shortest;
    final r = remaining;
    if (f != null) {
      rows.add(
        _row(
          _TrailMap.routeBlue,
          'Fastest',
          '${f.distanceKm.toStringAsFixed(0)} km · ${minutesLabel(f.durationMin)}',
        ),
      );
    }
    if (s != null) {
      rows.add(
        _row(
          AppColors.orange,
          'Shortest',
          '${s.distanceKm.toStringAsFixed(0)} km · ${minutesLabel(s.durationMin)}',
        ),
      );
    }
    if (r != null) {
      rows.add(
        _row(
          AppColors.ok,
          'To destination',
          '${r.distanceKm.toStringAsFixed(0)} km · ${minutesLabel(r.durationMin)} left',
        ),
      );
    }
    if (hasTrail) rows.add(_row(AppColors.plum, 'Traveled', 'so far'));
    if (rows.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xF2FFFFFF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: rows,
      ),
    );
  }

  Widget _row(Color c, String label, String detail) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 4,
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(
            fontSize: AppType.small,
            fontWeight: FontWeight.w800,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          detail,
          style: const TextStyle(
            fontSize: AppType.small,
            color: AppColors.slate,
          ),
        ),
      ],
    ),
  );
}

/// The live vehicle marker: a truck badge with a soft pulsing halo so it reads
/// as "live" on the map.
class _PulsingTruck extends StatefulWidget {
  const _PulsingTruck();

  @override
  State<_PulsingTruck> createState() => _PulsingTruckState();
}

class _PulsingTruckState extends State<_PulsingTruck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) {
        final v = _c.value; // 0 → 1
        return Stack(
          alignment: Alignment.center,
          children: [
            // Expanding, fading halo.
            Container(
              width: 24 + v * 30,
              height: 24 + v * 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.plum.withValues(alpha: (1 - v) * 0.30),
              ),
            ),
            child!,
          ],
        );
      },
      child: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: AppColors.plum,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
        child: const Icon(
          Icons.local_shipping_rounded,
          color: Colors.white,
          size: 20,
        ),
      ),
    );
  }
}

/// Small labelled circular pin for the route's start (S) and destination (D).
class _HandoverPin extends StatelessWidget {
  const _HandoverPin();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.plum, width: 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: const Icon(
        Icons.swap_horiz_outlined,
        size: 16,
        color: AppColors.plum,
      ),
    );
  }
}

class _DotPin extends StatelessWidget {
  final Color color;
  final String label;
  const _DotPin({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: AppType.small,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Shown in place of "Start tracking" when the LR's driver cannot be tracked:
/// none assigned, marked inactive, or a mobile that is missing / not 10 digits.
///
/// Pressing Start in these states can only fail, so the button is replaced by
/// the reason and the fix. Says WHY the driver matters — tracking follows their
/// phone — because "assign a driver" alone reads as bureaucracy to someone who
/// assumes the truck is what gets tracked. [editLr] false means the fix is on
/// the driver master, not the LR (the mobile).
class _DriverNote extends ConsumerWidget {
  final String message;
  final bool editLr;
  const _DriverNote({required this.message, this.editLr = true});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lrId = GoRouterState.of(context).pathParameters['id'];
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.warn.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.warn.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.person_off_outlined,
                size: 16,
                color: AppColors.warn,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    fontSize: AppType.small,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (editLr && lrId != null && lrId.isNotEmpty)
            AppButton(
              label: 'Assign a driver',
              icon: Icons.edit_outlined,
              kind: BtnKind.soft,
              small: true,
              onPressed: () => context.go('/lrs/$lrId/edit'),
            )
          else if (!editLr)
            AppButton(
              label: 'Open Drivers',
              icon: Icons.badge_outlined,
              kind: BtnKind.soft,
              small: true,
              onPressed: () => context.go('/masters/drivers'),
            ),
        ],
      ),
    );
  }
}

/// A plain grey line in place of the Start button — no fix the user can make
/// from here (no permission, or the LR is closed).
class _InfoNote extends StatelessWidget {
  final IconData icon;
  final String message;
  const _InfoNote({required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.inputBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: AppColors.slate),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: AppType.small,
                color: AppColors.slate,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown in place of "Start tracking" to someone without TRACKING_START.
///
/// Names the permission so the administrator being asked knows exactly which
/// toggle to tick, rather than the request arriving as "it isn't working".
/// "Driver  MANSAR   [Change]" — the Change action only for someone who may
/// change it (null [onChange] hides it).
class _DriverRow extends StatelessWidget {
  final String name;
  final VoidCallback? onChange;
  const _DriverRow({required this.name, required this.onChange});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const SizedBox(
            width: 74,
            child: Text(
              'Driver',
              style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
            ),
          ),
          Expanded(
            child: Text(
              name,
              style: const TextStyle(
                fontSize: AppType.small,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
          if (onChange != null)
            TextButton.icon(
              onPressed: onChange,
              icon: const Icon(Icons.swap_horiz_outlined, size: 16),
              label: const Text('Change'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.plum,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 28),
                textStyle: const TextStyle(
                  fontSize: AppType.small,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _NoStartPermissionNote extends StatelessWidget {
  const _NoStartPermissionNote();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.inputBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.line),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, size: 16, color: AppColors.slate),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Tracking has not been started for this LR. Ask an administrator '
              'to start it, or to grant you the "Start SIM tracking" '
              'permission.',
              style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
            ),
          ),
        ],
      ),
    );
  }
}

class _Panel extends ConsumerWidget {
  final LrTracking t;
  final bool rechecking;
  final VoidCallback onRecheck;
  final bool starting;
  final VoidCallback onStart;
  final bool sharing;
  final VoidCallback onShare;
  final bool stopping;
  final VoidCallback onStop;
  final VoidCallback onChangeDriver;
  const _Panel({
    required this.t,
    required this.rechecking,
    required this.onRecheck,
    required this.starting,
    required this.onStart,
    required this.sharing,
    required this.onShare,
    required this.stopping,
    required this.onStop,
    required this.onChangeDriver,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cur = t.current;
    // Mirrors the server gate on POST /tracking/lr/:id/start exactly. Read here
    // rather than threaded down from the screen so the check cannot drift away
    // from the button it guards.
    final canStart = ref.watch(currentUserProvider)?.canStartTracking ?? false;
    // Mirrors the server gate on POST .../change-driver (LR_EDIT or an admin
    // umbrella), on an open LR that has a driver to change.
    final canChangeDriver =
        (ref.watch(currentUserProvider)?.canEditLr ?? false) &&
        !t.lrClosed &&
        (t.driverName ?? '').isNotEmpty;
    final action = trackingActionFor(t, canStart: canStart);
    final tripLive = _tripLive(t.trackingState);
    final halt = t.currentHalt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Standing still right now (2 h+): first, because it is the one thing
        // on this screen that may need someone to act.
        if (halt != null) ...[
          HaltBanner(
            lrId: t.lrId,
            halt: halt,
            onChangeDriver: canChangeDriver ? onChangeDriver : null,
          ),
          const SizedBox(height: 16),
        ],
        // Consent card.
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: SectionTitle(
                      icon: Icons.sim_card_outlined,
                      title: 'SIM consent',
                    ),
                  ),
                  ConsentBadge(status: t.consentStatus),
                ],
              ),
              const SizedBox(height: 8),
              if ((t.consentSuggestion ?? '').isNotEmpty) ...[
                Text(
                  'Ask the driver to:',
                  style: const TextStyle(
                    fontSize: AppType.small,
                    color: AppColors.slate,
                  ),
                ),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.inputBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          t.consentSuggestion!,
                          style: const TextStyle(
                            fontSize: AppType.body,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Copy',
                        icon: const Icon(Icons.copy_outlined, size: 16),
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: t.consentSuggestion!),
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Copied')),
                          );
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
              ] else
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Consent must be approved by the driver before location fixes arrive.',
                    style: TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                  ),
                ),
              // No SCT trip yet (driver assigned after the LR was created) —
              // let the user start tracking on demand, IF they may.
              //
              // Without the permission the button is hidden rather than shown
              // and rejected: a button that always 403s is worse than no button.
              // A line takes its place, because a silently missing control reads
              // as "this LR cannot be tracked" and sends the operator chasing
              // the driver instead of their administrator.
              // The response says whether a driver is on the LR, whether its
              // mobile is usable and whether the LR is still open, so every
              // reason Start would fail is said UP FRONT (trackingActionFor).
              if (action != TrackingAction.none) ...[
                switch (action) {
                  TrackingAction.start || TrackingAction.restart => AppButton(
                    label: action == TrackingAction.restart
                        ? 'Restart tracking'
                        : 'Start tracking',
                    icon: Icons.play_arrow_outlined,
                    kind: BtnKind.primary,
                    small: true,
                    loading: starting,
                    onPressed: starting ? null : onStart,
                  ),
                  TrackingAction.noPermission => const _NoStartPermissionNote(),
                  TrackingAction.noDriver => const _DriverNote(
                    message:
                        'No driver assigned to this LR. SIM tracking follows '
                        'the driver’s mobile number, so one is needed before '
                        'a trip can start.',
                  ),
                  TrackingAction.inactiveDriver => _DriverNote(
                    message:
                        '${t.driverName} is marked inactive. Assign an active '
                        'driver to track this LR.',
                  ),
                  TrackingAction.badMobile => _DriverNote(
                    editLr: false,
                    message: (t.driverMobile ?? '').trim().isEmpty
                        ? '${t.driverName} has no mobile number. SIM tracking '
                              'follows it — add it in Masters → Drivers.'
                        : "${t.driverName}'s mobile (${t.driverMobile}) is not "
                              'a valid 10-digit number. Correct it in Masters → '
                              'Drivers, then start tracking.',
                  ),
                  TrackingAction.closed => const _InfoNote(
                    icon: Icons.flag_outlined,
                    message:
                        'This LR is delivered or cancelled, so it can no '
                        'longer be tracked.',
                  ),
                  TrackingAction.none => const SizedBox.shrink(),
                },
                const SizedBox(height: 8),
              ],
              // Only while a trip is live: before one exists (or after it is
              // over) a recheck can only report on a phone nobody is tracking.
              if (tripLive)
                AppButton(
                  label: 'Recheck consent',
                  icon: Icons.refresh_outlined,
                  kind: BtnKind.soft,
                  small: true,
                  loading: rechecking,
                  onPressed: rechecking ? null : onRecheck,
                ),
              // Share a public live-tracking link once a trip exists, so a
              // customer/consignee can watch the truck without an app login.
              if (t.trackingState != null) ...[
                const SizedBox(height: 8),
                AppButton(
                  label: 'Share live link',
                  icon: Icons.share_outlined,
                  kind: BtnKind.soft,
                  small: true,
                  loading: sharing,
                  onPressed: sharing ? null : onShare,
                ),
              ],
              // Stop a running trip by hand (same gate as Start).
              if (tripLive && canStart) ...[
                const SizedBox(height: 8),
                AppButton(
                  label: 'Stop tracking',
                  icon: Icons.stop_outlined,
                  kind: BtnKind.danger,
                  small: true,
                  loading: stopping,
                  onPressed: stopping ? null : onStop,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Trip meta.
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SectionTitle(icon: Icons.info_outline, title: 'Details'),
              const SizedBox(height: 8),
              if (t.isSpecial)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: SpecialVehiclePill(),
                ),
              _kv('LR', t.lrNumber ?? '—'),
              _kv('Route', '${t.fromCity ?? '?'} → ${t.toCity ?? '?'}'),
              if ((t.truckNumber ?? '').isNotEmpty)
                _kv('Vehicle', t.truckNumber!),
              if ((t.driverName ?? '').isNotEmpty)
                _DriverRow(
                  name: t.driverName!,
                  onChange: canChangeDriver ? onChangeDriver : null,
                ),
              if ((t.driverMobile ?? '').isNotEmpty)
                _kv('Driver mobile', t.driverMobile!),
              _kv('Tracking', t.trackingState ?? '—'),
              _kv(
                'Last fix',
                cur != null ? (cur.city ?? cur.address ?? 'Located') : '—',
              ),
              if (cur != null) _freshness(cur.at),
              // The map's latest fix still came from the previous driver's
              // phone: say so, rather than present it as where the truck is.
              if (t.fixBeforeDriverChange)
                _InfoNote(
                  icon: Icons.hourglass_top_outlined,
                  message:
                      'This location is from the previous driver’s phone. '
                      'Waiting for the first fix from ${t.driverName ?? 'the new driver'} '
                      '(after the SIM consent is approved).',
                ),
              if (t.remainingRoute != null)
                _kv(
                  'To destination',
                  '${t.remainingRoute!.distanceKm.toStringAsFixed(0)} km · ~${minutesLabel(t.eta?.remainingMin ?? t.remainingRoute!.durationMin)}',
                ),
              if (t.eta != null) EtaLine(eta: t.eta!),
              if (cur?.source != null)
                _kv('Source', cur!.source!.toUpperCase()),
              _kv('Fixes', '${t.history.length}'),
              const SizedBox(height: 8),
              // Set expectations: SIM fixes are periodic, not real-time GPS — so a
              // gap between updates is normal, not a stall.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.schedule_outlined,
                    size: 16,
                    color: AppColors.slate,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'SIM location updates about every 15–20 min. This map refreshes on its own.',
                      style: TextStyle(
                        fontSize: AppType.small,
                        color: AppColors.slate,
                        height: 1.3,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        // Who drove this trip, when the driver changed.
        if (t.driverChanges.isNotEmpty) ...[
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle(
                  icon: Icons.swap_horiz_outlined,
                  title: 'Driver changes',
                ),
                const SizedBox(height: 8),
                DriverHistory(changes: t.driverChanges),
              ],
            ),
          ),
        ],
        // Every halt of 2 h or more on this trip.
        if (t.haltsSupported) ...[
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionTitle(
                  icon: Icons.pause_circle_outline,
                  title: 'Halts',
                ),
                const SizedBox(height: 8),
                HaltTimeline(
                  halts: t.halts,
                  recordedFrom: t.isSpecial ? '1 h' : '2 h',
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // Colour-coded freshness of the latest fix so a stale position is obvious.
  Widget _freshness(DateTime? at) {
    Color c = AppColors.slate;
    String label = 'time unknown';
    if (at != null) {
      final mins = DateTime.now().difference(at).inMinutes;
      c = mins < 25
          ? AppColors.ok
          : (mins < 60 ? AppColors.warn : AppColors.slate);
      label = 'Updated ${relTime(at)}';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const SizedBox(width: 72),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: TextStyle(
              fontSize: AppType.small,
              color: c,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _kv(String k, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 74,
          child: Text(
            k,
            style: const TextStyle(
              fontSize: AppType.small,
              color: AppColors.slate,
            ),
          ),
        ),
        Expanded(
          child: Text(
            v,
            style: const TextStyle(
              fontSize: AppType.small,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );
}
