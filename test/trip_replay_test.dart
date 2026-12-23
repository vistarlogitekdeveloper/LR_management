import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/tracking/data/tracking_repository.dart';
import 'package:lr_management/features/tracking/data/trip_replay.dart';

void main() {
  final t0 = DateTime(2026, 12, 22, 6);
  TrackPoint p(double lat, int minutes, [String? city]) => TrackPoint(
    lat: lat,
    lng: 73.0,
    at: t0.add(Duration(minutes: minutes)),
    city: city,
  );
  // 0 → 60 min: lat 18 → 19; 60 → 120 min: lat 19 → 21.
  final pts = replayable([p(19, 60, 'B'), p(18, 0, 'A'), p(21, 120, 'C')]);

  test('fixes are put in time order', () {
    expect([for (final x in pts) x.city], ['A', 'B', 'C']);
  });

  test('start, end and points between fixes', () {
    expect(replayAt(pts, 0)!.at.latitude, 18);
    expect(replayAt(pts, 1)!.at.latitude, 21);
    // 30 min: halfway through the first leg.
    expect(replayAt(pts, 0.25)!.at.latitude, closeTo(18.5, 1e-9));
    // 90 min: halfway through the second leg.
    final f = replayAt(pts, 0.75)!;
    expect(f.at.latitude, closeTo(20, 1e-9));
    expect(f.time, t0.add(const Duration(minutes: 90)));
    expect(f.driven.length, 3); // A, B, then the truck
  });

  test('names the nearest fix', () {
    expect(replayAt(pts, 0.1)!.nearest.city, 'A');
    expect(replayAt(pts, 0.4)!.nearest.city, 'B');
  });

  test('needs two timed fixes', () {
    expect(replayAt(replayable([p(18, 0)]), 0.5), isNull);
    expect(replayable([const TrackPoint(lat: 1, lng: 1), p(18, 0)]).length, 1);
  });
}
