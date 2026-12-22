import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/shell/widgets/app_topbar.dart';

// On phones and tablets the page title sits in the shell's ☰ bar instead of
// a row of its own under it.
void main() {
  setUp(() => shellTitle.value = null);

  Future<void> pump(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const ShellBarTitle(fallback: Text('LOGO'))),
          body: ShellTitleScope(child: page),
        ),
      ),
    );
    await tester.pump();
  }

  Finder inBar(String text) =>
      find.descendant(of: find.byType(AppBar), matching: find.text(text));

  testWidgets('the title moves into the bar; subtitle and button stay', (
    tester,
  ) async {
    await pump(
      tester,
      Column(
        children: [
          AppTopbar(
            title: 'Lorry Receipts',
            subtitle: '7262 records',
            actions: [
              ElevatedButton(onPressed: () {}, child: const Text('Create LR')),
            ],
          ),
        ],
      ),
    );
    expect(inBar('Lorry Receipts'), findsOneWidget);
    expect(find.text('Lorry Receipts'), findsOneWidget);
    expect(find.text('LOGO'), findsNothing);
    expect(find.text('7262 records'), findsOneWidget);
    // Subtitle and button share one row.
    expect(
      tester.getCenter(find.text('Create LR')).dy,
      closeTo(tester.getCenter(find.text('7262 records')).dy, 12),
    );
  });

  testWidgets('a page with only a title takes no row at all', (tester) async {
    await pump(tester, const Column(children: [AppTopbar(title: 'Settings')]));
    expect(inBar('Settings'), findsOneWidget);
    expect(tester.getSize(find.byType(AppTopbar)).height, 0);
  });

  testWidgets('a page kept alive off screen does not take the bar', (
    tester,
  ) async {
    await pump(
      tester,
      const Column(
        children: [
          TickerMode(enabled: false, child: AppTopbar(title: 'Hidden')),
          AppTopbar(title: 'Shown'),
        ],
      ),
    );
    expect(inBar('Shown'), findsOneWidget);
    expect(find.text('Hidden'), findsNothing);
  });

  testWidgets('leaving for a page without a title brings the logo back', (
    tester,
  ) async {
    await pump(tester, const AppTopbar(title: 'Dashboard'));
    expect(inBar('Dashboard'), findsOneWidget);
    await pump(tester, const SizedBox());
    await tester.pump();
    expect(find.text('LOGO'), findsOneWidget);
  });

  testWidgets('outside the shell the title stays in the page', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AppTopbar(title: 'Print LR')),
      ),
    );
    await tester.pump();
    expect(find.text('Print LR'), findsOneWidget);
    expect(shellTitle.value, isNull);
  });
}
