// Quotation result: Won / No Result with a remark and history (22 Dec 2026).
import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/quotations/data/quotation_models.dart';
import 'package:lr_management/features/quotations/data/quotation_workbook.dart';
import 'package:lr_management/features/quotations/widgets/quotation_result.dart';

Quotation _won() => Quotation.fromJson({
  'id': 'q1',
  'number': 'VLP/TRAN/2026-27/005',
  'quotation_date': '2026-12-21',
  'customer_name': 'GALAXY TOOLING',
  'status': 'WON',
  'result_remark': 'PO received for 10 trips a month',
  'result_at': '2026-12-22T09:40:00Z',
  'resultBy': {'name': 'Shailesh Singh'},
  'results': [
    {
      'status': 'WON',
      'remark': 'PO received for 10 trips a month',
      'created_at': '2026-12-22T09:40:00Z',
      'createdBy': {'name': 'Shailesh Singh'},
    },
    {
      'status': 'NO_RESULT',
      'remark': 'Customer not replying',
      'created_at': '2026-12-21T12:00:00Z',
      'createdBy': {'name': 'Yash Thikekar'},
    },
  ],
  'lines': [
    {'from_city': 'Chakan', 'to_city': 'Hosur', 'rate': '38500.00'},
    {'from_city': 'Chakan', 'to_city': 'Salem', 'rate': '41000.00'},
  ],
});

void main() {
  test('statuses are Draft, Sent, Won and No Result', () {
    expect(QuotationStatus.values.map((s) => s.code), [
      'DRAFT',
      'SENT',
      'WON',
      'NO_RESULT',
    ]);
    expect(QuotationStatus.fromCode('NO_RESULT').label, 'No Result');
    expect(QuotationStatus.won.isResult, isTrue);
    expect(QuotationStatus.sent.isResult, isFalse);
  });

  test('reads the current result and its history', () {
    final q = _won();
    expect(q.status, QuotationStatus.won);
    expect(q.resultRemark, 'PO received for 10 trips a month');
    expect(q.resultByName, 'Shailesh Singh');
    expect(q.resultAt, DateTime.utc(2026, 12, 22, 9, 40));
    expect(q.results, hasLength(2));
    expect(q.results[1].status, QuotationStatus.noResult);
    expect(q.results[1].byName, 'Yash Thikekar');
  });

  test('a remark is required, 3 to 2000 characters', () {
    expect(validateResultRemark(''), 'Enter a remark');
    expect(validateResultRemark('   '), 'Enter a remark');
    expect(validateResultRemark('ok'), 'The remark is too short');
    expect(validateResultRemark('x' * 2001), 'At most 2,000 characters');
    expect(validateResultRemark('PO received'), isNull);
    expect(resultByLine('', null), '');
    expect(resultByLine('Shailesh Singh', null), 'by Shailesh Singh');
  });

  testWidgets('the dialog needs a remark, then returns the choice', (
    tester,
  ) async {
    ResultChoice? got;
    final q = Quotation.fromJson({
      'id': 'q2',
      'number': 'VLP/TRAN/2026-27/004',
      'quotation_date': '2026-12-21',
      'customer_name': 'Elegar Kerpen',
      'status': 'SENT',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                got = await showQuotationResultDialog(context, quotation: q),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('result-save')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a remark'), findsOneWidget);
    expect(got, isNull);

    await tester.tap(find.text('No Result'));
    await tester.enterText(
      find.byKey(const ValueKey('result-remark')),
      'Went with another vendor on price',
    );
    await tester.tap(find.byKey(const ValueKey('result-save')));
    await tester.pumpAndSettle();
    expect(got?.status, QuotationStatus.noResult);
    expect(got?.remark, 'Went with another vendor on price');
  });

  test('Excel carries the result, its remark and who set it', () {
    final book = Excel.decodeBytes(buildQuotationsWorkbook([_won()])!);
    final s = book.tables['Quotations']!;
    String at(String h) =>
        s.rows[1][quotationSheetHeaders.indexOf(h)]?.value.toString() ?? '';
    expect(at('Query Status'), 'Won');
    expect(at('Result Remark'), 'PO received for 10 trips a month');
    expect(at('Result By'), 'Shailesh Singh');
    expect(at('Result On'), isNotEmpty);

    // The Rates sheet: the same status and remark on every rate row.
    final rates = book.tables['Rates']!;
    expect(rateSheetHeaders, isNot(contains('Route Note')));
    expect(rates.maxRows, 3);
    for (final row in rates.rows.skip(1)) {
      String cell(String h) =>
          row[rateSheetHeaders.indexOf(h)]?.value.toString() ?? '';
      expect(cell('Query Status'), 'Won');
      expect(cell('Result Remark'), 'PO received for 10 trips a month');
      expect(cell('Customer Name'), at('Customer Name'));
    }
  });
}
