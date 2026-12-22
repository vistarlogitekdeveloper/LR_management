import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/masters/widgets/master_page.dart';

void main() {
  testWidgets('pulling a master list down reloads it, even when it is short', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var reloads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: MasterPage(
          title: 'Drivers',
          subtitle: '1 driver',
          icon: Icons.badge_outlined,
          columns: const ['Name'],
          rows: const [
            MasterRow(id: '1', cells: ['RAMESH']),
          ],
          onRefresh: () async => reloads++,
        ),
      ),
    );
    await tester.fling(find.text('RAMESH'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(reloads, 1);
  });
}
