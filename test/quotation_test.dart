// Customer quotations (19 Dec 2026): model, terms, amounts and the PDF.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/quotations/data/quotation_models.dart';
import 'package:lr_management/features/quotations/screens/quotation_editor_screen.dart';
import 'package:lr_management/features/quotations/widgets/quotation_pdf.dart';

const _terms =
    'All quoted rates are exclusive of GST. GST at the applicable rate (currently 18%) shall be charged extra.\n'
    'Detention: 19 ft – ₹1,500; 20/22 ft – ₹2,500; 32 ft – ₹3,500.\n'
    '\n'
    'This quotation shall remain valid until {valid_until}, unless extended or amended in writing by both parties.';

Quotation sample() => Quotation.fromJson({
  'id': 'q1',
  'number': 'VLP/TRAN/2026-27/001',
  'quotation_date': '2026-12-18',
  'valid_until': '2027-03-31',
  'customer_name': 'ACME Industries Ltd',
  'customer_address': 'Plot 12, MIDC Ranjangaon, Pune 412220',
  'contact_person': 'Mr. Rao / Logistics Manager',
  'subject': 'Quotation for Transportation Services',
  'terms': _terms,
  'status': 'SENT',
  'signatory_name': 'Sagar Sasane',
  'signatory_designation': 'Manager Commercial',
  'lines': [
    {
      'from_city': 'Ranjangaon',
      'to_city': 'Pantnagar',
      'trips_per_month': '10',
      'trips_per_year': '120',
      'zone': 'North',
      'vehicle_type': '32’ Container – 16 MT',
      'rate': '104000.00',
    },
    {
      'from_city': 'Ranjangaon',
      'to_city': 'Pantnagar',
      'trips_per_month': 'As required',
      'trips_per_year': 'As required',
      'zone': 'North',
      'vehicle_type': '22’ LPT – 10 MT',
      'rate': '77500.00',
    },
    {
      'from_city': 'Ranjangaon',
      'to_city': 'Hosur',
      'route_note': '15 trips',
      'trips_per_month': '16',
      'trips_per_year': '192',
      'zone': 'South',
      'vehicle_type': '19’ LPT – 7.2 MT',
      'rate': '38500.00',
    },
    {
      'from_city': 'Ranjangaon',
      'to_city': 'Jamshedpur',
      'trips_per_month': 'As required',
      'trips_per_year': 'As required',
      'zone': 'East',
      'vehicle_type': '32’ Container – 16 MT',
      'rate': '133000.00',
    },
  ],
});

void main() {
  // rootBundle (the logo asset) needs the test binding.
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reads a quotation and its rows from the server', () {
    final q = sample();
    expect(q.status, QuotationStatus.sent);
    expect(q.lines, hasLength(4));
    expect(q.lines[0].rate, 104000);
    expect(q.lines[2].toWithNote, 'Hosur (route note: 15 trips)');
    expect(q.lines[1].toWithNote, 'Pantnagar');
    expect(q.validUntil, DateTime(2027, 3, 31));
  });

  test('terms print numbered, blank lines dropped, validity filled in', () {
    final t = sample().termLines('31 March 2027');
    expect(t, hasLength(3));
    expect(t.last, contains('valid until 31 March 2027'));
  });

  test('amounts use Indian grouping, dates the long form', () {
    expect(quotationAmount(104000), '1,04,000');
    expect(quotationAmount(38500), '38,500');
    expect(quotationDate(DateTime(2026, 12, 18)), '18 December 2026');
  });

  test('a new quotation is valid until the end of the financial year', () {
    expect(financialYearEnd(DateTime(2026, 12, 19)), DateTime(2027, 3, 31));
    expect(financialYearEnd(DateTime(2027, 4, 2)), DateTime(2028, 3, 31));
  });

  test('the row sent to the server', () {
    expect(sample().lines[2].toJson(), {
      'from_city': 'Ranjangaon',
      'to_city': 'Hosur',
      'route_note': '15 trips',
      'trips_per_month': '16',
      'trips_per_year': '192',
      'zone': 'South',
      'vehicle_type': '19’ LPT – 7.2 MT',
      'rate': 38500.0,
    });
  });

  test('the PDF builds (and is saved when QUOTE_PDF_OUT is set)', () async {
    final bytes = await buildQuotationPdf(sample());
    expect(bytes.length, greaterThan(2000));
    final out = Platform.environment['QUOTE_PDF_OUT'];
    if (out != null && out.isNotEmpty) File(out).writeAsBytesSync(bytes);
  });
}
