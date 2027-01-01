import '../../../core/theme/glass.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/pills.dart';
import '../data/fleet_clusters.dart';
import '../data/tracking_repository.dart';
import '../data/signal_freshness.dart';
import '../data/trip_eta.dart';
import 'halt_widgets.dart';
import 'tracking_common.dart';
import '../../../core/theme/breakpoints.dart';
import '../../../core/theme/app_type.dart';

/// Fleet map + the side list of every actively-tracked vehicle. Tapping either
/// a marker or a tile opens that vehicle's trail at /tracking/lr/:id.
class FleetView extends StatelessWidget {
  static const _india = LatLng(22.9734, 78.6569);

  final List<FleetVehicle> vehicles;

  /// What the list shows when [vehicles] is empty (a default otherwise).
  final Widget? empty;
  const FleetView({super.key, required this.vehicles, this.empty});

  @override
  Widget build(BuildContext context) {
    final located = vehicles.where((v) => v.location != null).toList();
    final points = located
        .map((v) => LatLng(v.location!.lat, v.location!.lng))
        .toList();

    final map = RepaintBoundary(
      child: _FleetMap(vehicles: located, points: points, india: _india),
    );
    final list = _FleetList(vehicles: vehicles, empty: empty);

    return LayoutBuilder(
      builder: (context, c) {
        // Phones: the map fills the space and the truck list is a panel
        // dragged up over it, instead of map and list each getting half.
        if (c.maxWidth < Breakpoints.phone) {
          return _MapWithSheet(map: map, vehicles: vehicles, empty: empty);
        }
        if (c.maxWidth >= 1000) {
          return Row(
            children: [
              Expanded(child: map),
              Container(width: 1, color: AppColors.line),
              SizedBox(width: 340, child: list),
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 3, child: map),
            Container(height: 1, color: AppColors.line),
            Expanded(flex: 2, child: list),
          ],
        );
      },
    );
  }
}

class _FleetMap extends StatefulWidget {
  final List<FleetVehicle> vehicles; // only ones with a location
  final List<LatLng> points;
  final LatLng india;
  const _FleetMap({
    required this.vehicles,
    required this.points,
    required this.india,
  });

  @override
  State<_FleetMap> createState() => _FleetMapState();
}

class _FleetMapState extends State<_FleetMap>
    with SingleTickerProviderStateMixin {
  final _map = MapController();

  /// Where each truck was drawn before the latest refresh; pins glide from
  /// there to the new fix over a second instead of jumping.
  final Map<String, LatLng> _from = {};
  late final AnimationController _glide = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
    value: 1,
  );

  static LatLng _at(FleetVehicle v) => LatLng(v.location!.lat, v.location!.lng);

  @override
  void didUpdateWidget(covariant _FleetMap old) {
    super.didUpdateWidget(old);
    if (identical(old.vehicles, widget.vehicles)) return;
    // Start from where each pin is on screen now (mid-glide included).
    final t = Curves.easeInOut.transform(_glide.value);
    final drawn = <String, LatLng>{
      for (final v in old.vehicles) v.lrId: _drawnAt(v, t),
    };
    _from
      ..clear()
      ..addAll(drawn);
    final moved = widget.vehicles.any((v) {
      final p = _from[v.lrId];
      return p != null && p != _at(v);
    });
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (moved && !reduce) {
      _glide.forward(from: 0);
    } else {
      _glide.value = 1;
    }
  }

  LatLng _drawnAt(FleetVehicle v, double t) {
    final to = _at(v);
    final from = _from[v.lrId];
    if (from == null || t >= 1) return to;
    return LatLng(
      from.latitude + (to.latitude - from.latitude) * t,
      from.longitude + (to.longitude - from.longitude) * t,
    );
  }

  @override
  void dispose() {
    _glide.dispose();
    super.dispose();
  }

  /// Zoom the pins were grouped at; regrouped only when it moves a notch, not
  /// on every pan.
  double? _zoom;

  /// The truck whose card is open.
  String? _selectedId;

  void _onPosition(MapCamera camera, bool _) {
    final z = camera.zoom;
    if (_zoom == null || (z - _zoom!).abs() >= 0.25) {
      setState(() => _zoom = z);
    }
  }

  void _zoomInto(FleetCluster c) {
    if (_selectedId != null) setState(() => _selectedId = null);
    final pts = [
      for (final v in c.members) LatLng(v.location!.lat, v.location!.lng),
    ];
    final bounds = LatLngBounds.fromPoints(pts);
    final camera = _map.camera;
    // All at (nearly) one spot: step in, rather than fit a zero-size box.
    if ((bounds.north - bounds.south).abs() < 1e-4 &&
        (bounds.east - bounds.west).abs() < 1e-4) {
      _map.move(c.center, (camera.zoom + 3).clamp(3, 18));
      return;
    }
    _map.fitCamera(
      CameraFit.bounds(bounds: bounds, padding: const EdgeInsets.all(64)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final india = widget.india;
    final clusters = clusterFleet(widget.vehicles, _zoom ?? 5);
    final selected = widget.vehicles
        .where((v) => v.lrId == _selectedId)
        .firstOrNull;
    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: points.isNotEmpty ? points.first : india,
            initialZoom: points.isEmpty ? 5 : 7,
            // Fit only a real area: trucks all at one spot (two in the same
            // yard) make a zero-size box, whose "fit" zoom is infinite.
            initialCameraFit: spansArea(points)
                ? CameraFit.bounds(
                    bounds: LatLngBounds.fromPoints(points),
                    padding: const EdgeInsets.all(48),
                  )
                : null,
            onMapReady: () => _onPosition(_map.camera, false),
            onPositionChanged: _onPosition,
            onTap: (_, _) {
              if (_selectedId != null) setState(() => _selectedId = null);
            },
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
            AnimatedBuilder(
              animation: _glide,
              builder: (context, _) => MarkerLayer(
                markers: [
                  for (final c in clusters)
                    if (c.members.length > 1)
                      Marker(
                        point: c.center,
                        width: 48,
                        height: 48,
                        child: GestureDetector(
                          onTap: () => _zoomInto(c),
                          child: Tooltip(
                            message:
                                '${c.members.length} trucks here · tap to zoom in',
                            child: _ClusterPin(
                              count: c.members.length,
                              color: pinFill(c.worst),
                            ),
                          ),
                        ),
                      )
                    else
                      _truckMarker(
                        c.members.single,
                        _drawnAt(
                          c.members.single,
                          Curves.easeInOut.transform(_glide.value),
                        ),
                      ),
                ],
              ),
            ),
          ],
        ),
        if (selected != null)
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: _TruckCard(
                  v: selected,
                  onClose: () => setState(() => _selectedId = null),
                ),
              ),
            ),
          ),
        // On a phone the truck panel covers the bottom of the map, so the
        // credit and the legend chip move to the top right there.
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final phone = box.maxWidth < Breakpoints.phone;
              const credit = ColoredBox(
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
              );
              if (phone) {
                return const Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: EdgeInsets.all(8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        MapLegend(compact: true),
                        SizedBox(height: 4),
                        credit,
                      ],
                    ),
                  ),
                );
              }
              return Stack(
                children: [
                  const Positioned(bottom: 2, right: 2, child: credit),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: MapLegend(compact: box.maxHeight < 260),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (points.isEmpty)
          const Positioned(
            top: 12,
            left: 0,
            right: 0,
            child: Center(child: TrackingPill('No location fixes yet')),
          ),
      ],
    );
  }

  Marker _truckMarker(FleetVehicle v, LatLng at) => Marker(
    point: at,
    width: 44,
    height: 44,
    child: GestureDetector(
      // A small card first (who, where, ETA); the card opens the trip.
      onTap: () => setState(() => _selectedId = v.lrId),
      child: Tooltip(
        message: [
          '${v.isSpecial ? '★ SPECIAL · ' : ''}${v.lrNumber}${v.truckNumber != null ? ' · ${v.truckNumber}' : ''}',
          if (v.location?.city != null) v.location!.city!,
          if (v.location?.at != null) 'Last fix ${relTime(v.location!.at)}',
          if (v.halt != null && v.halt!.ongoing) haltSummary(v.halt!),
        ].join('\n'),
        child: _TruckPin(
          consent: v.consentStatus,
          freshness: freshnessOf(v.location?.at),
          halted: v.haltAlert,
          special: v.isSpecial,
        ),
      ),
    ),
  );
}

/// More than one distinct position, so fitting them all makes sense.
bool spansArea(List<LatLng> points) {
  if (points.length < 2) return false;
  final b = LatLngBounds.fromPoints(points);
  return (b.north - b.south).abs() > 1e-4 || (b.east - b.west).abs() > 1e-4;
}

/// Pin fill: red when halted too long, plum while awaiting a first fix,
/// else how fresh the last fix is ([MapLegend] explains them).
Color pinFill(FleetVehicle v) {
  if (v.haltAlert) return AppColors.danger;
  final f = freshnessOf(v.location?.at);
  return f == Freshness.awaiting ? AppColors.plum : f.color;
}

/// Several trucks close together: a numbered circle in the colour of the
/// one that most needs a look.
class _ClusterPin extends StatelessWidget {
  final int count;
  final Color color;
  const _ClusterPin({required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.white, width: 3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Text(
        '$count',
        style: const TextStyle(
          color: AppColors.white,
          fontWeight: FontWeight.w800,
          fontSize: AppType.title,
        ),
      ),
    );
  }
}

/// Tapped truck: the same facts as its list row, plus the driver's number
/// to copy and a button into the trip.
class _TruckCard extends StatelessWidget {
  final FleetVehicle v;
  final VoidCallback onClose;
  const _TruckCard({required this.v, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final mobile = (v.driverMobile ?? '').trim();
    return Material(
      color: AppColors.white,
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _VehicleTile(v: v),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.plum,
                    ),
                    onPressed: () => context.go('/tracking/lr/${v.lrId}'),
                    icon: const Icon(Icons.route_outlined, size: 18),
                    label: const Text('Open trip'),
                  ),
                  if (mobile.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: mobile));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('Copied driver number $mobile'),
                          ),
                        );
                      },
                      icon: const Icon(Icons.phone_outlined, size: 18),
                      label: Text(mobile),
                    ),
                  TextButton(onPressed: onClose, child: const Text('Close')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TruckPin extends StatelessWidget {
  final String? consent;

  /// How old the last fix is: live green, delayed amber, lost or a day+ grey
  /// (a day+ is not drawn as a moving truck); plum while awaiting a first fix.
  final Freshness freshness;

  /// Halted past its alert limit: drawn red, so it stands out.
  final bool halted;

  /// A special vehicle: a star badge on the pin.
  final bool special;
  const _TruckPin({
    this.consent,
    this.freshness = Freshness.live,
    this.halted = false,
    this.special = false,
  });

  @override
  Widget build(BuildContext context) {
    // Ring colour reflects consent so the fleet map reads at a glance: green =
    // consent granted (fixes flow), red = refused, amber = pending / unknown.
    // (It used to go green for anything containing "ALLOW", NOT_ALLOWED too.)
    final ring = switch (consentKind(consent)) {
      ConsentKind.granted => AppColors.ok,
      ConsentKind.refused => AppColors.danger,
      ConsentKind.pending || ConsentKind.unknown => AppColors.warn,
    };
    // Same colours as the freshness tags in the lists, plus red for a truck
    // halted past its limit; [MapLegend] explains them on the map.
    final fill = halted
        ? AppColors.danger
        : (freshness == Freshness.awaiting ? AppColors.plum : freshness.color);
    final pin = Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(color: ring, width: 3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: const Icon(
        Icons.local_shipping_rounded,
        color: Colors.white,
        size: 24,
      ),
    );
    if (!special) return pin;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        pin,
        Positioned(
          right: -4,
          top: -4,
          child: Container(
            padding: const EdgeInsets.all(4.0),
            decoration: const BoxDecoration(
              color: SpecialVehiclePill.color,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.star_rounded,
              color: Colors.white,
              size: 16,
            ),
          ),
        ),
      ],
    );
  }
}

/// Phone layout: full-size map, truck list in a drag-up panel. It starts
/// low enough to show the map and the first truck, and pulls up to fill the
/// screen.
class _MapWithSheet extends StatefulWidget {
  final Widget map;
  final List<FleetVehicle> vehicles;
  final Widget? empty;
  const _MapWithSheet({required this.map, required this.vehicles, this.empty});

  @override
  State<_MapWithSheet> createState() => _MapWithSheetState();
}

class _MapWithSheetState extends State<_MapWithSheet> {
  static const _half = 0.38, _full = 0.92;
  final _sheet = DraggableScrollableController();

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  /// Tapping the handle opens the list, or brings it back to half.
  void _toggle() {
    if (!_sheet.isAttached) return;
    final open = _sheet.size > (_half + _full) / 2;
    _sheet.animateTo(
      open ? _half : _full,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final vehicles = widget.vehicles;
    final empty = widget.empty;
    return Stack(
      children: [
        Positioned.fill(child: widget.map),
        DraggableScrollableSheet(
          controller: _sheet,
          initialChildSize: _half,
          minChildSize: 0.14,
          maxChildSize: _full,
          snap: true,
          snapSizes: const [_half],
          builder: (context, controller) => DecoratedBox(
            decoration: const BoxDecoration(
              // Over the map: the pins must not show through the list.
              color: AppColors.mist,
              borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
              boxShadow: [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 10,
                  offset: Offset(0, -2),
                ),
              ],
            ),
            // One list holds the grab handle and the trucks, so dragging
            // either moves the panel and then scrolls.
            // A mouse can drag it too (web lists ignore mouse drags by
            // default), for a narrow browser window on a computer.
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                children: [
                  InkWell(
                    onTap: _toggle,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                      child: Column(
                        children: [
                          Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: AppColors.line,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${vehicles.length} '
                            '${vehicles.length == 1 ? 'truck' : 'trucks'} · drag up or tap for the list',
                            style: const TextStyle(
                              fontSize: AppType.small,
                              color: AppColors.slate,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (vehicles.isEmpty)
                    empty ?? const _NoVehicles()
                  else
                    for (final v in locatedFirst(vehicles)) ...[
                      _VehicleTile(v: v),
                      const SizedBox(height: 8),
                    ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Located vehicles first, then the rest (awaiting first fix / consent).
/// A stable split, so the newest-fix-first order filterFleet gave survives.
List<FleetVehicle> locatedFirst(List<FleetVehicle> vehicles) => [
  ...vehicles.where((v) => v.location != null),
  ...vehicles.where((v) => v.location == null),
];

class _NoVehicles extends StatelessWidget {
  const _NoVehicles();

  @override
  Widget build(BuildContext context) => const TrackingEmptyState(
    icon: Icons.local_shipping_outlined,
    title: 'No vehicles on the road',
    message:
        'Tracking starts when an LR is created for a driver whose SIM '
        'consent is approved. Finished trips are on the History tab.',
  );
}

class _FleetList extends StatelessWidget {
  final List<FleetVehicle> vehicles;
  final Widget? empty;
  const _FleetList({required this.vehicles, this.empty});

  @override
  Widget build(BuildContext context) {
    if (vehicles.isEmpty) return empty ?? const _NoVehicles();
    final sorted = locatedFirst(vehicles);
    return ListView.separated(
      padding: const EdgeInsets.all(8),
      itemCount: sorted.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, i) => _VehicleTile(v: sorted[i]),
    );
  }
}

class _VehicleTile extends StatelessWidget {
  final FleetVehicle v;
  const _VehicleTile({required this.v});

  @override
  Widget build(BuildContext context) {
    final loc = v.location;
    return Material(
      color: Glass.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => context.go('/tracking/lr/${v.lrId}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      v.lrNumber,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                        fontSize: AppType.body,
                      ),
                    ),
                  ),
                  if (v.isSpecial) ...[
                    const SpecialVehiclePill(compact: true),
                    const SizedBox(width: 8),
                  ],
                  ConsentBadge(status: v.consentStatus),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                [
                  if (v.truckNumber != null && v.truckNumber!.isNotEmpty)
                    v.truckNumber,
                  if (v.driverName != null && v.driverName!.isNotEmpty)
                    v.driverName,
                ].join(' · '),
                style: const TextStyle(
                  fontSize: AppType.small,
                  color: AppColors.slate,
                ),
                overflow: TextOverflow.ellipsis,
              ),
              if ((v.fromCity ?? '').isNotEmpty || (v.toCity ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${v.fromCity ?? '?'} → ${v.toCity ?? '?'}',
                    style: const TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.slate,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    loc != null
                        ? Icons.place_rounded
                        : Icons.location_disabled_outlined,
                    size: 16,
                    color: loc != null ? AppColors.plum : AppColors.slate,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      loc != null
                          ? '${loc.city ?? 'Located'} · ${relTime(loc.at)}'
                          : 'Awaiting first fix',
                      style: const TextStyle(
                        fontSize: AppType.small,
                        color: AppColors.slate,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (loc != null) FreshnessTag(freshnessOf(loc.at)),
                ],
              ),
              if (v.signal == FleetSignal.noSignal)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '${staleFor(v)} — mark the LR Delivered to stop '
                    'tracking.',
                    style: const TextStyle(
                      fontSize: AppType.small,
                      fontWeight: FontWeight.w700,
                      color: AppColors.danger,
                    ),
                  ),
                ),
              if (v.eta != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    v.late
                        ? 'Late ~${minutesLabel(v.eta!.lateByMin)} · ETA ${formatDateTime(v.eta!.etaAt!)}'
                        : 'ETA ~${formatDateTime(v.eta!.etaAt!)} · ${v.eta!.remainingKm?.round() ?? '?'} km to go',
                    style: TextStyle(
                      fontSize: AppType.small,
                      fontWeight: FontWeight.w700,
                      color: v.late ? AppColors.danger : AppColors.ok,
                    ),
                  ),
                ),
              if (v.halt != null && v.halt!.ongoing)
                HaltLine(lrId: v.lrId, halt: v.halt!),
            ],
          ),
        ),
      ),
    );
  }
}

/// "No signal for 39 days" / "No location for 2 days" — from the last fix, else
/// from when tracking began.
String staleFor(FleetVehicle v, {DateTime? now}) {
  final since = v.location?.at ?? v.trackingSince;
  final what = v.location != null ? 'No signal' : 'No location';
  if (since == null) return '$what for over a day';
  final d = (now ?? DateTime.now()).difference(since);
  final days = d.inDays;
  return days >= 1
      ? '$what for $days day${days == 1 ? '' : 's'}'
      : '$what for ${d.inHours} h';
}

/// What the pin colours and the ring mean, in the map's corner.
class MapLegend extends StatelessWidget {
  const MapLegend({super.key, this.compact = false});

  /// A one-line chip that explains the colours on tap.
  final bool compact;

  static const _items = [
    (AppColors.ok, 'Live'),
    (AppColors.warn, 'Delayed 1h+'),
    (AppColors.slate, 'Signal lost'),
    (AppColors.danger, 'Halted too long'),
  ];

  @override
  Widget build(BuildContext context) {
    return compact ? _compact() : _full();
  }

  Widget _compact() {
    return Tooltip(
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      message: [
        for (final (_, label) in _items) label,
        'Ring: green = SIM consent given',
      ].join('\n'),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppColors.white.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (color, _) in _items)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.only(right: 4),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            const SizedBox(width: 4),
            const Text(
              'Pin colours',
              style: TextStyle(fontSize: AppType.small, color: AppColors.ink),
            ),
          ],
        ),
      ),
    );
  }

  Widget _full() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (color, label) in _items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: const TextStyle(
                      fontSize: AppType.small,
                      color: AppColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          const Text(
            'Ring: green = SIM consent given',
            style: TextStyle(fontSize: AppType.small, color: AppColors.slate),
          ),
        ],
      ),
    );
  }
}
