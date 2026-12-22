import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/shared/widgets/loading_shimmer.dart';

void main() {
  double opacity(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find.descendant(
          of: find.byType(FadeIn),
          matching: find.byType(FadeTransition),
        ),
      )
      .opacity
      .value;

  testWidgets('content fades in over 150 ms', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: FadeIn(child: Text('LR'))));
    expect(opacity(tester), lessThan(0.1));
    await tester.pump(const Duration(milliseconds: 160));
    expect(opacity(tester), 1);
  });

  testWidgets('no fade when the device asks for reduced motion', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: FadeIn(child: Text('LR')),
        ),
      ),
    );
    expect(opacity(tester), 1);
  });
}
