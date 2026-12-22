import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/core/theme/app_theme.dart';
import 'package:lr_management/shared/widgets/app_message.dart';

void main() {
  testWidgets('an error message has a marker, a close button and 6 s', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(
                context,
              ).showSnackBar(errorSnackBar('Could not save')),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save'), findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.duration, const Duration(seconds: 6));
    expect(bar.showCloseIcon, isTrue);
    // Floating, from the shared theme.
    final theme = Theme.of(tester.element(find.byType(SnackBar)));
    expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
  });
}
