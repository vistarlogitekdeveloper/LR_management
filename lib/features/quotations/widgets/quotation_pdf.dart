import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/quotation_models.dart';

// The quotation PDF, laid out as the agreed "QUOTATION FORMAT" (19 Dec 2026):
// company title, the details grid, the letter, the rate table, the terms, the
// LOI request and the signature block, with the company name at the top
// right and in the footer of every page.
//
// Vistar branding (21 Dec 2026, asked by Sagar Sasane): the logo top left
// and the logo's colours: plum headings and table header, a magenta-to-
// orange accent rule under the letterhead, light plum label cells.
//
// Built-in Helvetica only (instant, no font fetch), so text goes through
// _ascii(): ₹ prints as "Rs" and typographic quotes / dashes become ASCII.

// Vistar colours (AppColors.plum and the logo's magenta / orange).
const _navy = PdfColor.fromInt(0xFF7A1F6E); // plum: headings, table header
const _magenta = PdfColor.fromInt(0xFFB5179E);
const _orange = PdfColor.fromInt(0xFFF5821F);
const _grey = PdfColor.fromInt(0xFF5E5466);
const _labelFill = PdfColor.fromInt(0xFFF4E8F2);
const _stripe = PdfColor.fromInt(0xFFFBF5FA);
const _company = 'VISTAR LOGITEK PRIVATE LIMITED';
const _companyTitle = 'Vistar Logitek Private Limited';

final _money = NumberFormat.decimalPattern('en_IN');
final _longDate = DateFormat('d MMMM yyyy');

String _ascii(String s) => s
    .replaceAll('–', '-')
    .replaceAll('—', '-')
    .replaceAll('‘', "'")
    .replaceAll('’', "'")
    .replaceAll('“', '"')
    .replaceAll('”', '"')
    .replaceAll('•', '-')
    .replaceAll('₹', 'Rs ')
    .replaceAll(' ', ' ');

pw.Widget _t(
  String s, {
  double size = 9.5,
  bool bold = false,
  bool italic = false,
  PdfColor color = PdfColors.black,
  pw.TextAlign? align,
}) => pw.Text(
  _ascii(s),
  textAlign: align,
  style: pw.TextStyle(
    fontSize: size,
    fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    fontStyle: italic ? pw.FontStyle.italic : pw.FontStyle.normal,
    color: color,
    lineSpacing: 1.5,
  ),
);

/// "1,04,000"; whole rupees, Indian grouping.
String quotationAmount(double v) => _money.format(v.round());

/// "18 December 2026"
String quotationDate(DateTime d) => _longDate.format(d);

pw.Widget _cell(String s, {bool label = false, bool italic = false}) =>
    pw.Container(
      color: label ? _labelFill : null,
      // An alignment makes the cell take the full row height, so the label
      // fill reaches the bottom when a value wraps.
      alignment: pw.Alignment.topLeft,
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: _t(
        s,
        size: 9.5,
        bold: label,
        italic: italic,
        color: label ? _navy : PdfColors.black,
      ),
    );

Future<Uint8List> buildQuotationPdf(
  Quotation q, {
  PdfPageFormat format = PdfPageFormat.a4,
}) async {
  final doc = pw.Document(
    title: 'Quotation ${q.number}',
    author: _companyTitle,
  );
  final validText = q.validUntil == null ? '' : quotationDate(q.validUntil!);
  final customer = q.customerName.trim();
  final address = q.customerAddress.trim();
  String orPlaceholder(String v, String p) => v.isEmpty ? p : v;

  final details = pw.Table(
    border: pw.TableBorder.all(color: PdfColors.black, width: 0.6),
    // Label cells fill the whole row height when an address wraps.
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.full,
    columnWidths: const {
      0: pw.FlexColumnWidth(1.25),
      1: pw.FlexColumnWidth(2.5),
      2: pw.FlexColumnWidth(1.25),
      3: pw.FlexColumnWidth(2.5),
    },
    children: [
      pw.TableRow(
        children: [
          _cell('Quotation Ref. No.', label: true),
          _cell(q.number),
          _cell('Quotation Date', label: true),
          _cell(quotationDate(q.date)),
        ],
      ),
      pw.TableRow(
        children: [
          _cell('Customer Name', label: true),
          _cell(
            orPlaceholder(customer, '[Customer Name]'),
            italic: customer.isEmpty,
          ),
          _cell('Valid Until', label: true),
          _cell(validText),
        ],
      ),
      pw.TableRow(
        children: [
          _cell('Customer Address', label: true),
          _cell(
            orPlaceholder(address, '[Customer Address]'),
            italic: address.isEmpty,
          ),
          _cell('Contact Person', label: true),
          _cell(
            orPlaceholder(q.contactBlock, '[Name / Designation]'),
            italic: q.contactBlock.isEmpty,
          ),
        ],
      ),
    ],
  );

  const headers = [
    'From',
    'To / Destination',
    'Trips / Month\n(Forecast)',
    'Trips / Year\n(Forecast)',
    'Zone',
    'Vehicle Type',
    'Rate (Rs)',
  ];
  final rates = pw.Table(
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: PdfColors.grey400, width: 0.4),
      verticalInside: pw.BorderSide(color: PdfColors.grey400, width: 0.4),
      bottom: pw.BorderSide(color: PdfColors.grey600, width: 0.6),
    ),
    columnWidths: const {
      0: pw.FlexColumnWidth(1.25),
      1: pw.FlexColumnWidth(1.9),
      2: pw.FlexColumnWidth(1.05),
      3: pw.FlexColumnWidth(1.05),
      4: pw.FlexColumnWidth(0.8),
      5: pw.FlexColumnWidth(2.2),
      6: pw.FlexColumnWidth(1.05),
    },
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _navy),
        children: [
          for (final h in headers)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 5,
                vertical: 4,
              ),
              child: _t(h, size: 8.5, bold: true, color: PdfColors.white),
            ),
        ],
      ),
      for (var i = 0; i < q.lines.length; i++)
        pw.TableRow(
          decoration: pw.BoxDecoration(color: i.isOdd ? _stripe : null),
          children: [
            for (final v in [
              q.lines[i].fromCity,
              q.lines[i].toWithNote,
              q.lines[i].tripsPerMonth,
              q.lines[i].tripsPerYear,
              q.lines[i].zone,
              q.lines[i].vehicleType,
              quotationAmount(q.lines[i].rate),
            ])
              pw.Padding(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 3,
                ),
                child: _t(v, size: 8.5),
              ),
          ],
        ),
    ],
  );

  final terms = q.termLines(validText);

  pw.MemoryImage? logo;
  try {
    final data = await rootBundle.load('assets/images/vistar_logo_pdf.png');
    logo = pw.MemoryImage(data.buffer.asUint8List());
  } catch (_) {
    logo = null; // the PDF still builds without it
  }

  // Thin magenta-to-orange rule, the logo's swoosh colours.
  pw.Widget accent() => pw.Container(
    height: 3,
    decoration: const pw.BoxDecoration(
      gradient: pw.LinearGradient(colors: [_navy, _magenta, _orange]),
    ),
  );

  doc.addPage(
    pw.MultiPage(
      pageFormat: format,
      margin: const pw.EdgeInsets.fromLTRB(42, 36, 42, 40),
      header: (_) => pw.Column(
        children: [
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              if (logo != null) pw.Image(logo, height: 34),
              pw.Spacer(),
              _t(_company, size: 9, bold: true, color: _navy),
            ],
          ),
          pw.SizedBox(height: 4),
          accent(),
        ],
      ),
      footer: (_) => pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          accent(),
          pw.SizedBox(height: 4),
          _t(
            '$_companyTitle  |  Transportation Services Quotation',
            size: 8,
            color: _grey,
          ),
        ],
      ),
      build: (_) => [
        pw.SizedBox(height: 8),
        pw.Center(child: _t(_company, size: 20, bold: true, color: _navy)),
        pw.SizedBox(height: 4),
        pw.Center(
          child: _t(
            'TRANSPORTATION SERVICE QUOTATION',
            size: 13,
            bold: true,
            color: _grey,
          ),
        ),
        pw.SizedBox(height: 12),
        details,
        pw.SizedBox(height: 16),
        _t('To,', bold: true),
        pw.SizedBox(height: 4),
        _t(orPlaceholder(customer, '[Customer Name]')),
        _t(orPlaceholder(address, '[Customer Address]')),
        pw.SizedBox(height: 8),
        pw.RichText(
          text: pw.TextSpan(
            style: const pw.TextStyle(fontSize: 9.5),
            children: [
              pw.TextSpan(
                text: 'Subject: ',
                style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              ),
              pw.TextSpan(text: _ascii(q.subject)),
            ],
          ),
        ),
        pw.SizedBox(height: 6),
        _t("Dear Sir / Ma'am,"),
        pw.SizedBox(height: 6),
        _t(
          'Greetings from $_companyTitle. We sincerely appreciate the opportunity '
          'to submit our transportation quotation. Based on the requirements '
          'shared, please find our proposed vehicle-wise and route-wise rates below.',
        ),
        pw.SizedBox(height: 8),
        rates,
        pw.SizedBox(height: 16),
        _t('TERMS & CONDITIONS', size: 12, bold: true, color: _magenta),
        pw.SizedBox(height: 6),
        for (var i = 0; i < terms.length; i++)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(width: 16, child: _t('${i + 1}.', bold: true)),
                pw.Expanded(child: _t(terms[i])),
              ],
            ),
          ),
        pw.SizedBox(height: 6),
        _t('Request for LOI / Service Agreement', bold: true, color: _magenta),
        pw.SizedBox(height: 4),
        _t(
          'To enable us to deploy vehicles, allocate the necessary resources, and '
          'commence services without delay, we request you to issue a Letter of '
          'Intent (LOI) or execute the Service Agreement at your earliest '
          'convenience. Upon receipt, we will initiate vehicle planning and '
          'coordinate service commencement in line with your operational requirements.',
        ),
        pw.SizedBox(height: 4),
        _t(
          'We look forward to establishing a long-term and mutually beneficial business relationship.',
        ),
        pw.SizedBox(height: 4),
        _t('Yours faithfully,'),
        pw.SizedBox(height: 4),
        _t('For $_companyTitle', bold: true, color: _navy),
        pw.SizedBox(height: 22),
        _t('Authorised Signatory'),
        _t(
          'Name: ${q.signatoryName.trim().isEmpty ? '__________________________' : q.signatoryName.trim()}',
        ),
        _t(
          'Designation: ${q.signatoryDesignation.trim().isEmpty ? '_____________________' : q.signatoryDesignation.trim()}',
        ),
        // Not on quotations from before the number was asked for.
        if (q.signatoryMobile.trim().isNotEmpty)
          _t('Contact No.: ${q.signatoryMobile.trim()}'),
      ],
    ),
  );
  return doc.save();
}
