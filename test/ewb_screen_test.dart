// The "EWB Validator" counted the digits and then said "Valid" in green. Nobody
// asks the government portal, so the screen must not claim that a bill is valid.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/features/auth/providers/auth_provider.dart';
import 'package:lr_management/features/ewb/data/ewb_repository.dart';
import 'package:lr_management/features/ewb/providers/ewb_providers.dart';
import 'package:lr_management/features/ewb/screens/ewb_screen.dart';
import 'package:lr_management/shared/models/user.dart';

void main() {
  testWidgets('lists the bills and offers no check', (tester) async {
    tester.view.physicalSize = const Size(1500, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith(
            (ref) => const AppUser(
              id: 'u1',
              username: 'op',
              role: UserRole.operator,
              name: 'Operator',
              permissions: ['LR_VIEW', 'LR_EDIT'],
            ),
          ),
          ewbListProvider.overrideWith(
            (ref) async => [
              EwbRecord(
                id: 'e1',
                number: '123456789012',
                lrId: 'l1',
                lrNumber: 'LR/PUN/26-27/00001',
                expiry: DateTime.now().add(const Duration(days: 30)),
              ),
            ],
          ),
        ],
        child: const MaterialApp(home: EwbScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('123456789012'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    expect(find.text('Validate'), findsNothing);
    expect(find.textContaining('Valid'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });
}
