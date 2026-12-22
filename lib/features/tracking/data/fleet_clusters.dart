import 'dart:math';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'signal_freshness.dart';
import 'tracking_repository.dart';

/// Trucks close enough on screen to share one map pin.
class FleetCluster {
  final List<FleetVehicle> members;
  final LatLng center;
  const FleetCluster(this.members, this.center);

  /// The member that most needs a look, so the group pin takes its colour:
  /// halted too long, then no signal, signal lost, delayed, live.
  FleetVehicle get worst =>
      members.reduce((a, b) => attentionRank(b) > attentionRank(a) ? b : a);
}

/// Higher = needs attention sooner.
int attentionRank(FleetVehicle v) {
  if (v.haltAlert) return 5;
  return switch (freshnessOf(v.location?.at)) {
    Freshness.noSignal => 4,
    Freshness.lost => 3,
    Freshness.delayed => 2,
    Freshness.awaiting => 1,
    Freshness.live => 0,
  };
}

/// Groups [vehicles] (each with a location) whose pins would sit within
/// [radiusPx] of each other at [zoom]. Greedy and in list order, which is
/// plenty for a fleet of a few hundred; positions are compared in the map's
/// own pixel space, so groups split apart as the user zooms in.
List<FleetCluster> clusterFleet(
  List<FleetVehicle> vehicles,
  double zoom, {
  double radiusPx = 44,
}) {
  const crs = Epsg3857();
  final groups = <(Point<double> anchor, List<FleetVehicle> members)>[];
  for (final v in vehicles) {
    final loc = v.location;
    if (loc == null) continue;
    final p = crs.latLngToPoint(LatLng(loc.lat, loc.lng), zoom);
    final hit = groups.indexWhere((g) => g.$1.distanceTo(p) <= radiusPx);
    if (hit >= 0) {
      groups[hit].$2.add(v);
    } else {
      groups.add((p, [v]));
    }
  }
  return [
    for (final g in groups)
      FleetCluster(
        g.$2,
        LatLng(
          g.$2.map((v) => v.location!.lat).reduce((a, b) => a + b) /
              g.$2.length,
          g.$2.map((v) => v.location!.lng).reduce((a, b) => a + b) /
              g.$2.length,
        ),
      ),
  ];
}
