import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/shared/widgets/loading_shimmer.dart';

void main() {
  final shapes = <String, Widget>{
    for (final s in SkeletonShape.values) s.name: PageSkeleton(shape: s),
    'map': const MapPageSkeleton(),
    'dashboard': const SingleChildScrollView(child: DashboardSkeleton()),
  };

  for (final width in [360.0, 1440.0]) {
    for (final e in shapes.entries) {
      testWidgets('${e.key} skeleton fits a ${width.toInt()} px screen', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(MaterialApp(home: Scaffold(body: e.value)));
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
        expect(find.byType(ShimmerBox), findsWidgets);
      });
    }
  }

  testWidgets('placeholders stay still when animations are turned off', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ShimmerRows(rows: 2),
        ),
      ),
    );
    await tester.pump();

    expect(tester.hasRunningAnimations, isFalse);
  });
}
