import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/tracking/data/fleet_clusters.dart';
import 'package:lr_management/features/tracking/data/tracking_repository.dart';

// Trucks parked in one city used to sit on top of each other on the fleet
// map; close ones now share a numbered pin that splits as you zoom in.
void main() {
  final now = DateTime.now();
  FleetVehicle at(String id, double lat, double lng, {int hoursAgo = 0}) =>
      FleetVehicle(
        lrId: id,
        lrNumber: id,
        signal: FleetSignal.live,
        consentStatus: 'ALLOWED',
        trackingState: 'RUNNING',
        regionCode: 'PUN',
        location: TrackPoint(
          lat: lat,
          lng: lng,
          at: now.subtract(Duration(hours: hoursAgo)),
        ),
      );

  // Two trucks ~1 km apart in Pune, one in Chennai.
  final fleet = [
    at('pune-1', 18.52, 73.85),
    at('pune-2', 18.53, 73.86, hoursAgo: 8),
    at('chennai', 13.08, 80.27),
  ];

  test('zoomed out, nearby trucks share a pin', () {
    final c = clusterFleet(fleet, 6);
    expect(c.length, 2);
    final pune = c.firstWhere((x) => x.members.length == 2);
    expect(pune.center.latitude, closeTo(18.525, 1e-9));
  });

  test('zoomed in, they split apart', () {
    expect(clusterFleet(fleet, 15).length, 3);
  });

  test('a group takes the colour of the truck that needs a look', () {
    final pune = clusterFleet(
      fleet,
      6,
    ).firstWhere((x) => x.members.length == 2);
    // pune-2 lost its signal 8 h ago; pune-1 is live.
    expect(pune.worst.lrId, 'pune-2');
  });

  test('trucks without a location are left off the map', () {
    final none = FleetVehicle(
      lrId: 'x',
      lrNumber: 'x',
      signal: FleetSignal.awaiting,
      consentStatus: null,
      trackingState: null,
      regionCode: 'PUN',
    );
    expect(clusterFleet([none], 6), isEmpty);
  });
}
