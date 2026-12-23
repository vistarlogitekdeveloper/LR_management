import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/lr/widgets/form_steps_bar.dart';

void main() {
  testWidgets('counts required steps, marks done / error, and taps', (
    tester,
  ) async {
    int? tapped;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FormStepsBar(
            steps: const [
              FormStep('Customer', done: true),
              FormStep('Parties', hasError: true),
              FormStep('E-Way Bill', optional: true),
              FormStep('Freight & Payment'),
            ],
            current: 1,
            onTap: (i) => tapped = i,
          ),
        ),
      ),
    );
    expect(find.text('1 of 3 done'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsOneWidget); // Customer
    expect(find.byIcon(Icons.priority_high), findsOneWidget); // Parties
    expect(find.text('E-Way Bill (optional)'), findsOneWidget);
    expect(find.text('4'), findsOneWidget); // not done: its number
    expect(
      find.bySemanticsLabel('Step 2, Parties, needs fixing'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Freight & Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Freight & Payment'));
    expect(tapped, 3);
  });
}
