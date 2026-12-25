import 'package:excel/excel.dart';
import 'package:intl/intl.dart';

import 'quotation_models.dart';

/// "Download Excel" on the Quotations list (21 Dec 2026): two sheets,
/// Quotations (one row per quotation) and Rates (one row per rate line).
/// 22 Dec 2026: the Quotations sheet shows each quotation's routes, vehicles
/// and rates; Subject, Rate Rows, Designation, Created By, Sent To and
/// Reminders were taken off it.
/// 25 Dec 2026: "Query Status" on both sheets, where a sent quotation reads
/// Follow-up; the Rates sheet has the Result Remark and no Route Note.

const quotationSheetHeaders = [
  'Sr.no.',
  'Quotation No.',
  'Quotation Date',
  'Valid Until',
  'Query Status',
  'Result Remark',
  'Result On',
  'Result By',
  'Customer Name',
  'Customer Address',
  'Contact Person',
  'Contact Mobile',
  'Customer Email',
  'Route',
  'Vehicle Type',
  'Rate (Rs)',
  'Halting / day (Rs)',
  'Payment Credit (days)',
  'Signatory',
  'Sent On',
  'Last Reminder',
];

const rateSheetHeaders = [
  'Sr.no.',
  'Quotation No.',
  'Quotation Date',
  'Query Status',
  'Result Remark',
  'Customer Name',
  'From',
  'To / Destination',
  'Trips / Month',
  'Trips / Year',
  'Zone',
  'Vehicle Type',
  'Rate (Rs)',
  'Halting / day (Rs)',
];

const _quotationWidths = <double>[
  7,
  24,
  15,
  15,
  13,
  40,
  18,
  20,
  30,
  40,
  26,
  18,
  32,
  26,
  24,
  14,
  15,
  12,
  20,
  18,
  18,
];
const _rateWidths = <double>[
  7,
  24,
  15,
  13,
  40,
  30,
  18,
  22,
  13,
  13,
  10,
  26,
  13,
  15,
];

final _date = DateFormat('dd-MM-yyyy');
final _dateTime = DateFormat('dd-MM-yyyy HH:mm');

String _d(DateTime? d) => d == null ? '' : _date.format(d);
String _dt(DateTime? d) => d == null ? '' : _dateTime.format(d.toLocal());

/// The status as the sheets word it: a quotation that was sent and has no
/// result yet is one to follow up.
String _queryStatus(Quotation q) =>
    q.status == QuotationStatus.sent ? 'Follow-up' : q.status.label;

/// One Quotations-sheet row, in [quotationSheetHeaders] order.
List<Object> quotationSheetRow(int serial, Quotation q) => [
  serial,
  q.number,
  _d(q.date),
  _d(q.validUntil),
  _queryStatus(q),
  q.resultRemark,
  _dt(q.resultAt),
  q.resultByName,
  q.customerName,
  q.customerAddress,
  q.contactPerson,
  q.contactMobile,
  q.customerEmail,
  ..._rateColumns(q),
  q.paymentDays,
  q.signatoryName,
  _dt(q.sentAt),
  _dt(q.lastReminderAt),
];

final _rupees = NumberFormat.decimalPattern('en_IN');

/// Route, Vehicle Type, Rate and Halting for the Quotations sheet. One rate
/// row gives plain numbers (they add up in Excel); several give one line
/// each, in the order of the quotation, so the cell reads like the PDF.
List<Object> _rateColumns(Quotation q) {
  final lines = q.lines;
  if (lines.isEmpty) return ['', '', '', ''];
  String route(QuotationLine l) =>
      [l.fromCity, l.toCity].where((c) => c.trim().isNotEmpty).join(' → ');
  if (lines.length == 1) {
    final l = lines.single;
    return [route(l), l.vehicleType, l.rate, l.haltingCharge ?? ''];
  }
  String each(String Function(QuotationLine) f) => lines.map(f).join('\n');
  return [
    each(route),
    each((l) => l.vehicleType),
    each((l) => _rupees.format(l.rate)),
    each(
      (l) => l.haltingCharge == null ? '-' : _rupees.format(l.haltingCharge),
    ),
  ];
}

/// Rates-sheet rows for one quotation, in [rateSheetHeaders] order; the
/// serial continues from [firstSerial].
List<List<Object>> rateSheetRows(int firstSerial, Quotation q) => [
  for (var i = 0; i < q.lines.length; i++)
    [
      firstSerial + i,
      q.number,
      _d(q.date),
      _queryStatus(q),
      q.resultRemark,
      q.customerName,
      q.lines[i].fromCity,
      q.lines[i].toCity,
      q.lines[i].tripsPerMonth,
      q.lines[i].tripsPerYear,
      q.lines[i].zone,
      q.lines[i].vehicleType,
      q.lines[i].rate,
      q.lines[i].haltingCharge ?? '',
    ],
];

Border _thin() => Border(borderStyle: BorderStyle.Thin);

final _headerStyle = CellStyle(
  bold: true,
  fontSize: 10,
  fontColorHex: ExcelColor.white,
  backgroundColorHex: ExcelColor.fromHexString('#7A1F6E'),
  horizontalAlign: HorizontalAlign.Center,
  verticalAlign: VerticalAlign.Center,
  textWrapping: TextWrapping.WrapText,
  leftBorder: _thin(),
  rightBorder: _thin(),
  topBorder: _thin(),
  bottomBorder: _thin(),
);

final _bodyStyle = CellStyle(
  verticalAlign: VerticalAlign.Top,
  textWrapping: TextWrapping.WrapText,
  leftBorder: _thin(),
  rightBorder: _thin(),
  topBorder: _thin(),
  bottomBorder: _thin(),
);

final _amountStyle = _bodyStyle.copyWith(numberFormat: NumFormat.standard_4);

CellValue _cell(Object v) => switch (v) {
  int n => IntCellValue(n),
  double n => DoubleCellValue(n),
  _ => TextCellValue('$v'),
};

void _fill(
  Sheet sheet,
  List<String> headers,
  List<double> widths,
  List<List<Object>> rows,
) {
  for (var c = 0; c < headers.length; c++) {
    final cell = sheet.cell(
      CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0),
    );
    cell.value = TextCellValue(headers[c]);
    cell.cellStyle = _headerStyle;
    sheet.setColumnWidth(c, widths[c]);
  }
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      final v = rows[r][c];
      final cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 1),
      );
      cell.value = _cell(v);
      cell.cellStyle = v is double ? _amountStyle : _bodyStyle;
    }
  }
}

/// The .xlsx bytes for [quotations] (each with its rate lines loaded).
List<int>? buildQuotationsWorkbook(List<Quotation> quotations) {
  final excel = Excel.createExcel();
  final first = excel.getDefaultSheet() ?? 'Sheet1';
  excel.rename(first, 'Quotations');
  final rates = <List<Object>>[];
  for (final q in quotations) {
    rates.addAll(rateSheetRows(rates.length + 1, q));
  }
  _fill(excel['Quotations'], quotationSheetHeaders, _quotationWidths, [
    for (var i = 0; i < quotations.length; i++)
      quotationSheetRow(i + 1, quotations[i]),
  ]);
  _fill(excel['Rates'], rateSheetHeaders, _rateWidths, rates);
  excel.setDefaultSheet('Quotations');
  return excel.encode();
}
