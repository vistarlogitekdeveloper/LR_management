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
  Future<void> show(WidgetTester tester, List<EwbRecord> bills) async {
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
          ewbListProvider.overrideWith((ref) async => bills),
        ],
        child: const MaterialApp(home: EwbScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists the bills and offers no check', (tester) async {
    await show(tester, [
      EwbRecord(
        id: 'e1',
        number: '123456789012',
        lrId: 'l1',
        lrNumber: 'LR/PUN/26-27/00001',
        expiry: DateTime.now().add(const Duration(days: 30)),
      ),
    ]);
    expect(find.text('123456789012'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    expect(find.text('Validate'), findsNothing);
    expect(find.textContaining('Valid'), findsNothing);
    expect(find.byType(TextField), findsNothing);
  });

  test('the days left do not depend on the time of day', () {
    final bill = EwbRecord.fromJson({'id': 'e', 'expiry_at': '2027-03-28'});
    for (final (hour, minute) in [(0, 0), (0, 1), (12, 0), (23, 59)]) {
      int? on(int month, int day) =>
          bill.daysLeft(DateTime(2027, month, day, hour, minute));
      expect(on(3, 29), -1, reason: 'the day after, $hour:$minute');
      expect(on(3, 28), 0, reason: 'its last day, $hour:$minute');
      expect(on(3, 27), 1, reason: 'the day before, $hour:$minute');
      expect(on(2, 28), 28, reason: 'across a month, $hour:$minute');
    }
    expect(
      const EwbRecord(id: 'e', number: '1').daysLeft(DateTime(2027)),
      null,
    );
  });

  // The server sends a date, and a bill is valid until the end of that day. The
  // app compared it with the time of day: on its last day a bill was "Expired",
  // and counted as expiring soon as well.
  testWidgets('a bill is expired after its last day, not on it', (
    tester,
  ) async {
    final now = DateTime.now();
    String day(int offset) =>
        DateTime(now.year, now.month, now.day + offset).toIso8601String();
    await show(tester, [
      for (final offset in [-1, 0, 1, 3, 4])
        EwbRecord.fromJson({
          'id': 'e$offset',
          'number': '${700000000000 + offset}',
          'expiry_at': day(offset).substring(0, 10),
        }),
    ]);
    String badge(int offset) => tester
        .widget<DataTable>(find.byType(DataTable))
        .rows[[-1, 0, 1, 3, 4].indexOf(offset)]
        .cells[4]
        .child
        .badgeText;
    expect(
      {
        for (final o in [-1, 0, 1, 3, 4]) o: badge(o),
      },
      {-1: 'Expired', 0: 'Last day', 1: '1d left', 3: '3d left', 4: 'OK'},
    );
    String count(String label) => tester
        .widgetList<Text>(
          find.descendant(
            of: find
                .ancestor(of: find.text(label), matching: find.byType(Column))
                .first,
            matching: find.byType(Text),
          ),
        )
        .map((t) => t.data!)
        .singleWhere((t) => int.tryParse(t) != null);
    expect(count('EWBs Issued'), '5');
    expect(count('Expiring ≤ 3 days'), '3');
    expect(count('Expired'), '1');
  });
}

extension on Widget {
  String get badgeText => ((this as Container).child! as Text).data!;
}
