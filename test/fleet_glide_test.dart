import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/tracking/data/tracking_repository.dart';
import 'package:lr_management/features/tracking/widgets/fleet_view.dart';

// At each refresh a truck's pin glides to its new fix instead of jumping.
void main() {
  FleetVehicle at(double lat) => FleetVehicle(
    lrId: '1',
    lrNumber: 'LR/1',
    signal: FleetSignal.live,
    consentStatus: 'ALLOWED',
    trackingState: 'RUNNING',
    regionCode: 'PUN',
    location: TrackPoint(lat: lat, lng: 73.8, at: DateTime.now()),
  );

  Future<void> show(
    WidgetTester tester,
    FleetVehicle v, {
    bool reduce = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(1200, 800),
          disableAnimations: reduce,
        ),
        child: Scaffold(body: FleetView(vehicles: [v])),
      ),
    ),
  );

  double pinLat(WidgetTester tester) => tester
      .widget<MarkerLayer>(find.byType(MarkerLayer))
      .markers
      .single
      .point
      .latitude;

  testWidgets('moves part way, then arrives', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(tester, at(18.0));
    await tester.pump();
    expect(pinLat(tester), 18.0);

    await show(tester, at(19.0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(pinLat(tester), inExclusiveRange(18.0, 19.0));

    await tester.pump(const Duration(milliseconds: 600));
    expect(pinLat(tester), 19.0);
  });

  testWidgets('jumps straight there with reduced motion', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await show(tester, at(18.0), reduce: true);
    await tester.pump();
    await show(tester, at(19.0), reduce: true);
    await tester.pump();
    expect(pinLat(tester), 19.0);
  });
}
