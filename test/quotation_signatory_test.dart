// The signatory's contact no. and suggestions from earlier quotations
// (30 Dec 2026).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/lookups/providers/lookups_provider.dart';
import 'package:lr_management/features/masters/data/routes_repository.dart';
import 'package:lr_management/features/masters/providers/master_providers.dart';
import 'package:lr_management/features/quotations/data/quotation_models.dart';
import 'package:lr_management/features/quotations/data/quotation_repository.dart';
import 'package:lr_management/features/quotations/providers/quotation_providers.dart';
import 'package:lr_management/features/quotations/screens/quotation_editor_screen.dart';

class _Repo implements QuotationRepository {
  _Repo({this.fail = false});
  final bool fail;

  @override
  Future<({String subject, String terms, String reminder})> defaults() async =>
      (subject: 'Quotation', terms: 'One term', reminder: '');

  @override
  Future<List<Signatory>> signatories() async => fail
      ? throw Exception('older server')
      : const [
          Signatory(
            name: 'Asha Rao',
            designation: 'Manager Commercial',
            mobile: '90000 00001',
          ),
          Signatory(name: 'Vikram Shah', designation: 'Head'),
        ];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _NoRoutes implements RoutesRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw StateError('no server');
}

Future<void> _open(WidgetTester tester, _Repo repo) async {
  tester.view.physicalSize = const Size(1400, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        quotationRepositoryProvider.overrideWithValue(repo),
        customerPartiesProvider.overrideWithValue(const []),
        routesProvider.overrideWith((ref) => RoutesNotifier(_NoRoutes())),
        lookupsMapProvider.overrideWithValue(const {}),
      ],
      child: MaterialApp(
        // The test font is far wider than the app's; keep labels in one line.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.7)),
          child: child!,
        ),
        home: const QuotationEditorScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _text(WidgetTester tester, String key) =>
    tester.widget<TextFormField>(find.byKey(ValueKey(key))).controller!.text;

void main() {
  testWidgets('picking a name fills the designation and contact no.', (
    tester,
  ) async {
    await _open(tester, _Repo());
    expect(find.text('Signatory Contact No.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('signatory-name')));
    await tester.pumpAndSettle();
    // Suggested as soon as the box is opened, before typing.
    expect(find.text('Manager Commercial · 90000 00001'), findsOneWidget);
    expect(find.text('Vikram Shah'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('signatory-name')), 'ash');
    await tester.pumpAndSettle();
    expect(find.text('Vikram Shah'), findsNothing);
    await tester.tap(find.text('Asha Rao'));
    await tester.pumpAndSettle();
    expect(_text(tester, 'signatory-name'), 'Asha Rao');
    expect(_text(tester, 'signatory-designation'), 'Manager Commercial');
    expect(_text(tester, 'signatory-mobile'), '90000 00001');
  });

  testWidgets('a new name can be typed, also without suggestions', (
    tester,
  ) async {
    await _open(tester, _Repo(fail: true));
    await tester.enterText(
      find.byKey(const ValueKey('signatory-name')),
      'New Person',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(_text(tester, 'signatory-name'), 'New Person');
    expect(_text(tester, 'signatory-mobile'), isEmpty);
    expect(tester.takeException(), isNull);
  });
}
