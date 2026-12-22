import 'package:excel/excel.dart';
import 'package:intl/intl.dart';

import 'quotation_models.dart';

/// "Download Excel" on the Quotations list (21 Dec 2026): two sheets,
/// Quotations (one row per quotation) and Rates (one row per rate line).

const quotationSheetHeaders = [
  'Sr.no.',
  'Quotation No.',
  'Quotation Date',
  'Valid Until',
  'Status',
  'Result Remark',
  'Result On',
  'Result By',
  'Customer Name',
  'Customer Address',
  'Contact Person',
  'Contact Mobile',
  'Customer Email',
  'Subject',
  'Payment Credit (days)',
  'Rate Rows',
  'Signatory',
  'Designation',
  'Created By',
  'Sent On',
  'Sent To',
  'Reminders',
  'Last Reminder',
];

const rateSheetHeaders = [
  'Sr.no.',
  'Quotation No.',
  'Quotation Date',
  'Status',
  'Customer Name',
  'From',
  'To / Destination',
  'Route Note',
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
  11,
  40,
  18,
  20,
  30,
  40,
  26,
  18,
  32,
  34,
  12,
  10,
  20,
  22,
  18,
  18,
  32,
  10,
  18,
];
const _rateWidths = <double>[
  7,
  24,
  15,
  11,
  30,
  18,
  22,
  18,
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

/// One Quotations-sheet row, in [quotationSheetHeaders] order.
List<Object> quotationSheetRow(int serial, Quotation q) => [
  serial,
  q.number,
  _d(q.date),
  _d(q.validUntil),
  q.status.label,
  q.resultRemark,
  _dt(q.resultAt),
  q.resultByName,
  q.customerName,
  q.customerAddress,
  q.contactPerson,
  q.contactMobile,
  q.customerEmail,
  q.subject,
  q.paymentDays,
  q.lines.isNotEmpty ? q.lines.length : q.lineCount,
  q.signatoryName,
  q.signatoryDesignation,
  q.createdByName,
  _dt(q.sentAt),
  q.sentTo,
  q.reminderCount,
  _dt(q.lastReminderAt),
];

/// Rates-sheet rows for one quotation, in [rateSheetHeaders] order; the
/// serial continues from [firstSerial].
List<List<Object>> rateSheetRows(int firstSerial, Quotation q) => [
  for (var i = 0; i < q.lines.length; i++)
    [
      firstSerial + i,
      q.number,
      _d(q.date),
      q.status.label,
      q.customerName,
      q.lines[i].fromCity,
      q.lines[i].toCity,
      q.lines[i].routeNote,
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
