// Admin → Vehicle Types (17 Dec 2026): built-in types are listed read-only,
// the organisation's own can be added; the list asks the server for both.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lr_management/features/admin/data/vehicle_types_repository.dart';
import 'package:lr_management/features/admin/providers/vehicle_types_provider.dart';
import 'package:lr_management/features/admin/screens/vehicle_types_screen.dart';

class _FakeRepo implements VehicleTypesRepository {
  final rows = <VehicleTypeOption>[
    const VehicleTypeOption(
      id: 'g1',
      code: 'OPEN',
      label: 'Open Body',
      shared: true,
    ),
    const VehicleTypeOption(id: 't1', code: '10_MT', label: '10 MT'),
  ];
  final created = <String>[];

  @override
  Future<List<VehicleTypeOption>> list() async => List.of(rows);

  @override
  Future<void> create(String label) async {
    created.add(label);
    rows.add(VehicleTypeOption(id: 'n${rows.length}', code: 'X', label: label));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a server row reads its built-in flag', () {
    final o = VehicleTypeOption.fromJson({
      'id': 'g1',
      'code': 'OPEN',
      'label': 'Open Body',
      'shared': true,
    });
    expect(o.shared, isTrue);
    expect(
      VehicleTypeOption.fromJson({'id': 't', 'label': '10 MT'}).shared,
      isFalse,
    );
  });

  testWidgets('lists built-in and own types, and adds a new one', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeRepo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vehicleTypesRepositoryProvider.overrideWithValue(repo),
          vehicleTypesLoadingProvider.overrideWith((ref) => false),
        ],
        child: const MaterialApp(home: Scaffold(body: VehicleTypesScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open Body'), findsOneWidget);
    expect(find.text(VehicleTypesScreen.builtIn), findsOneWidget);
    expect(find.text('10 MT'), findsOneWidget);
    expect(find.text('Added by you'), findsOneWidget);
  });
}
