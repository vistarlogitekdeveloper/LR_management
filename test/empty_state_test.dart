import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/masters/widgets/master_page.dart';
import 'package:lr_management/shared/widgets/empty_state.dart';

// An empty list says what it is and offers the next step, instead of a grey
// "No records".
void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pump();
  }

  testWidgets('an empty master offers Add', (tester) async {
    var added = 0;
    await pump(
      tester,
      MasterPage(
        title: 'Parties',
        subtitle: '',
        icon: Icons.business_outlined,
        columns: const ['Name'],
        rows: const [],
        canEdit: true,
        onAdd: () => added++,
      ),
    );
    expect(find.text('No parties yet'), findsOneWidget);
    await tester.tap(
      find.descendant(of: find.byType(EmptyState), matching: find.text('Add')),
    );
    expect(added, 1);
  });

  testWidgets('without permission to add, no button', (tester) async {
    await pump(
      tester,
      const MasterPage(
        title: 'Parties',
        subtitle: '',
        icon: Icons.business_outlined,
        columns: ['Name'],
        rows: [],
      ),
    );
    expect(find.text('No parties yet'), findsOneWidget);
    expect(
      find.descendant(of: find.byType(EmptyState), matching: find.text('Add')),
      findsNothing,
    );
  });
}
