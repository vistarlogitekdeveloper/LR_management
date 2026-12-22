import 'package:latlong2/latlong.dart';

import 'tracking_repository.dart';

/// One moment of a trip replay.
class ReplayFrame {
  /// Where the truck was, between the two fixes around [time].
  final LatLng at;
  final DateTime time;

  /// The trail driven so far, ending at [at].
  final List<LatLng> driven;

  /// The fix nearest [time], for its place name.
  final TrackPoint nearest;

  const ReplayFrame({
    required this.at,
    required this.time,
    required this.driven,
    required this.nearest,
  });
}

/// The fixes a replay can use: timed and in order.
List<TrackPoint> replayable(List<TrackPoint> history) {
  final pts = history.where((p) => p.at != null).toList()
    ..sort((a, b) => a.at!.compareTo(b.at!));
  return pts;
}

/// The trip at [fraction] (0 = first fix, 1 = last) of its time span, moving
/// in a straight line between consecutive fixes. Null with fewer than two
/// timed fixes.
ReplayFrame? replayAt(List<TrackPoint> pts, double fraction) {
  if (pts.length < 2) return null;
  final f = fraction.clamp(0.0, 1.0);
  final start = pts.first.at!, end = pts.last.at!;
  final span = end.difference(start).inMilliseconds;
  final time = start.add(Duration(milliseconds: (span * f).round()));

  var i = 0;
  while (i < pts.length - 2 && !pts[i + 1].at!.isAfter(time)) {
    i++;
  }
  final a = pts[i], b = pts[i + 1];
  final seg = b.at!.difference(a.at!).inMilliseconds;
  final t = seg <= 0
      ? 1.0
      : (time.difference(a.at!).inMilliseconds / seg).clamp(0.0, 1.0);
  final at = LatLng(a.lat + (b.lat - a.lat) * t, a.lng + (b.lng - a.lng) * t);
  return ReplayFrame(
    at: at,
    time: time,
    driven: [for (final p in pts.take(i + 1)) LatLng(p.lat, p.lng), at],
    nearest: t < 0.5 ? a : b,
  );
}
