import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/tracking/data/tracking_repository.dart';
import 'package:lr_management/features/tracking/widgets/fleet_filters.dart';
import 'package:lr_management/shared/widgets/searchable_field.dart';

// On a phone the filters above the tracking map used to take ~250 px: search,
// region and three rows of chips. They now take two short rows.
void main() {
  FleetVehicle v(String n, String region) => FleetVehicle(
    lrId: n,
    lrNumber: n,
    signal: FleetSignal.live,
    consentStatus: 'ALLOWED',
    trackingState: 'RUNNING',
    regionCode: region,
  );
  final fleet = [v('1', 'PUN'), v('2', 'SBN'), v('3', 'PUN')];

  Future<void> pumpAt(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            // As on the tracking screen: in a Column, above the map.
            body: Column(children: [FleetFilters(all: fleet)]),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  for (final width in [360.0, 375.0, 412.0]) {
    testWidgets('$width px: search and region share a row, chips one row', (
      tester,
    ) async {
      await pumpAt(tester, width);
      expect(tester.takeException(), isNull);

      final search = tester.getRect(find.byType(TextField));
      final region = tester.getRect(
        find.byWidgetPredicate((w) => w is SearchableField),
      );
      expect(region.center.dy, closeTo(search.center.dy, 4));
      expect(region.left, greaterThan(search.right));
      expect(region.right, lessThanOrEqualTo(width));

      final first = tester.getRect(find.textContaining('Live now'));
      final last = tester.getRect(find.textContaining('All running'));
      expect(last.center.dy, closeTo(first.center.dy, 1));

      // Whole block: two rows plus padding.
      expect(tester.getSize(find.byType(FleetFilters)).height, lessThan(130));
    });
  }
}
