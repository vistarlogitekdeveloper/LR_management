import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/core/router/nav_items.dart';
import 'package:lr_management/core/theme/app_spacing.dart';
import 'package:lr_management/core/utils/debouncer.dart';
import 'package:lr_management/shared/widgets/table_scroll.dart';

void main() {
  group('activeNavPath', () {
    const paths = ['/dashboard', '/lrs', '/lrs/new', '/masters/parties'];

    test('Create LR lights up only Create LR, not Lorry Receipts too', () {
      expect(activeNavPath('/lrs/new', paths), '/lrs/new');
    });

    test('an LR page lights up Lorry Receipts', () {
      expect(activeNavPath('/lrs/123', paths), '/lrs');
      expect(activeNavPath('/lrs/123/edit', paths), '/lrs');
      expect(activeNavPath('/lrs', paths), '/lrs');
    });

    test('the dashboard matches only itself', () {
      expect(activeNavPath('/dashboard', paths), '/dashboard');
      expect(activeNavPath('/dashboard/x', paths), isNull);
    });

    test('a look-alike prefix does not match', () {
      expect(activeNavPath('/lrsx', paths), isNull);
      expect(activeNavPath('/profile', paths), isNull);
    });
  });

  group('backPath', () {
    test('returns an in-app path', () {
      expect(backPath('/dashboard', '/lrs'), '/dashboard');
      expect(backPath('/ewb', '/lrs'), '/ewb');
    });

    test('falls back for missing or outside paths', () {
      expect(backPath(null, '/lrs'), '/lrs');
      expect(backPath('', '/lrs'), '/lrs');
      expect(backPath('dashboard', '/lrs'), '/lrs');
      expect(backPath('//evil.example', '/lrs'), '/lrs');
      expect(backPath('https://evil.example', '/lrs'), '/lrs');
      expect(backPath('/x://y', '/lrs'), '/lrs');
    });
  });

  test('page spacing is 8, 12 and 16 by screen width', () {
    expect(AppSpacing.pageOf(360), 8);
    expect(AppSpacing.pageOf(768), 12);
    expect(AppSpacing.pageOf(1920), 16);
  });

  testWidgets('Debouncer runs once, after typing pauses', (tester) async {
    final d = Debouncer();
    var runs = 0;
    for (var i = 0; i < 5; i++) {
      d(() => runs++);
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(runs, 0);
    await tester.pump(const Duration(milliseconds: 300));
    expect(runs, 1);
  });

  testWidgets('TableScroll stretches a narrow table to the full width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TableScroll(
            child: DataTable(
              columns: const [
                DataColumn(label: Text('LR'), columnWidth: flexColumn),
                DataColumn(label: Text('Status')),
              ],
              rows: const [
                DataRow(cells: [DataCell(Text('1')), DataCell(Text('Ok'))]),
              ],
            ),
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(DataTable)).width, 1600);
  });
}
