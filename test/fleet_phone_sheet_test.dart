import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/tracking/data/tracking_repository.dart';
import 'package:lr_management/features/tracking/widgets/fleet_view.dart';

void main() {
  FleetVehicle v(String id, {double lat = 18.5}) => FleetVehicle(
    lrId: id,
    lrNumber: 'LR/$id',
    signal: FleetSignal.live,
    consentStatus: 'ALLOWED',
    trackingState: 'RUNNING',
    regionCode: 'PUN',
    location: TrackPoint(lat: lat, lng: 73.8, at: DateTime.now()),
  );

  Future<void> pumpAt(
    WidgetTester tester,
    double width, {
    List<FleetVehicle>? fleet,
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FleetView(vehicles: fleet ?? [v('1'), v('2', lat: 19.1)]),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('phone: full map with the trucks in a drag-up panel', (
    tester,
  ) async {
    await pumpAt(tester, 390);
    expect(find.byType(DraggableScrollableSheet), findsOneWidget);
    expect(find.text('2 trucks · drag up or tap for the list'), findsOneWidget);
    expect(find.text('LR/1'), findsOneWidget);
    expect(find.text('Pin colours'), findsOneWidget);

    // Tapping the handle opens the list to nearly full height, and back.
    double top() => tester
        .getTopLeft(find.text('2 trucks · drag up or tap for the list'))
        .dy;
    final half = top();
    await tester.tap(find.text('2 trucks · drag up or tap for the list'));
    await tester.pumpAndSettle();
    expect(top(), lessThan(half - 200));
    await tester.tap(find.text('2 trucks · drag up or tap for the list'));
    await tester.pumpAndSettle();
    expect(top(), closeTo(half, 1));
  });

  testWidgets('wider screens keep map and list side by side', (tester) async {
    await pumpAt(tester, 1200);
    expect(find.byType(DraggableScrollableSheet), findsNothing);
    expect(find.text('LR/1'), findsOneWidget);
  });

  testWidgets('trucks all at one spot do not break the map', (tester) async {
    // Two trucks parked in the same yard: their bounds have no size.
    await pumpAt(tester, 1200, fleet: [v('1'), v('2')]);
    expect(tester.takeException(), isNull);
    expect(find.text('2'), findsOneWidget); // one grouped pin
  });
}
