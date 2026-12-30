// Quotation field checks and the "Download Excel" workbook (21 Dec 2026).
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/quotations/data/quotation_models.dart';
import 'package:lr_management/features/quotations/data/quotation_validators.dart';
import 'package:lr_management/features/quotations/data/quotation_workbook.dart';

Quotation _q() => Quotation.fromJson({
  'id': 'q1',
  'number': 'VLP/TRAN/2026-27/005',
  'quotation_date': '2026-12-21',
  'valid_until': '2027-03-31',
  'customer_name': 'GALAXY TOOLING',
  'customer_address': 'Chakan, Pune',
  'contact_person': 'Mr. Patil',
  'contact_mobile': '98765 43210',
  'customer_email': 'buyer@galaxy.in',
  'status': 'SENT',
  'payment_days': 15,
  'reminder_count': 1,
  'createdBy': {'name': 'Shailesh Singh'},
  'lines': [
    {
      'from_city': 'Chakan',
      'to_city': 'Hosur',
      'trips_per_month': '10',
      'trips_per_year': '120',
      'zone': 'South',
      'vehicle_type': '19’ LPT – 7.2 MT',
      'rate': '38500.00',
      'halting_charge': '1500',
    },
    {
      'from_city': 'Chakan',
      'to_city': 'Pantnagar',
      'trips_per_month': 'As required',
      'zone': 'North',
      'vehicle_type': '32’ Container',
      'rate': '104000',
    },
  ],
});

void main() {
  test('required fields say what is missing', () {
    expect(validateCustomerName(''), 'Enter the customer name');
    expect(validateCustomerName('  '), 'Enter the customer name');
    expect(validateCustomerName('A'), 'Customer name is too short');
    expect(validateCustomerName('12345'), 'Customer name must have letters');
    expect(validateCustomerName('GALAXY TOOLING'), isNull);
    expect(validateCustomerAddress(''), 'Enter the customer address');
    expect(validateCustomerAddress('Chakan, Pune'), isNull);
    expect(validateSubject(''), 'Enter the subject');
    expect(validateSignatoryName(''), 'Enter the signatory name');
    expect(validateSignatoryName('Sagar Sasane'), isNull);
    expect(validateSignatoryName('Sagar 123'), 'Letters, spaces and dots only');
    expect(validateSignatoryDesignation('Manager Commercial'), isNull);
    expect(validateSignatoryMobile(' '), 'Enter the contact number');
    expect(validateSignatoryMobile('12345'), startsWith('Enter a 10-digit'));
    expect(validateSignatoryMobile('90000 00001'), isNull);
    expect(validateVehicleType(''), 'Enter the vehicle type');
    expect(validateCity('', 'from city'), 'Enter the from city');
    expect(validateCity('Hosur', 'destination'), isNull);
    expect(validateTerms(''), 'Enter at least one term');
  });

  test('optional fields are checked only when filled', () {
    expect(validateContactPerson(''), isNull);
    expect(validateContactPerson('Mr. Rao / Logistics'), isNull);
    expect(validateContactPerson('123'), 'Contact person must have letters');
    expect(validateContactMobile(''), isNull);
    expect(validateContactMobile('98765 43210, 99887 76655'), isNull);
    expect(validateContactMobile('12345'), isNotNull);
    expect(validateCustomerEmail(''), isNull);
    expect(validateCustomerEmail('a@x.in, b@y.co.in'), isNull);
    expect(validateCustomerEmail('a@x.in, b@y'), 'Not a valid e-mail: b@y');
    expect(validateZone('South'), isNull);
    expect(validateZone('12'), 'Zone must have letters');
    expect(validateRouteNote('x' * 201), 'At most 200 characters');
  });

  test('Valid Until: required, not before the quotation date', () {
    final d = DateTime(2026, 12, 21);
    expect(validateValidUntil(d, null), 'Pick the Valid Until date');
    expect(
      validateValidUntil(d, DateTime(2026, 12, 20)),
      'Cannot be before the quotation date',
    );
    expect(validateValidUntil(d, DateTime(2026, 12, 21, 9)), isNull);
    expect(validateValidUntil(d, DateTime(2027, 3, 31)), isNull);
  });

  test('trips: a whole number or words', () {
    expect(validateTrips(''), isNull);
    expect(validateTrips('10'), isNull);
    expect(validateTrips('As required'), isNull);
    expect(validateTrips('0'), 'Between 1 and 99,999');
    expect(validateTrips('10.5'), 'A whole number, or text like "As required"');
    expect(
      validateTrips('10 trips'),
      'A whole number, or text like "As required"',
    );
    expect(validateTripsYear('120', '10'), isNull);
    expect(validateTripsYear('5', '10'), 'Less than Trips / Month');
    expect(validateTripsYear('As required', '10'), isNull);
  });

  test('rate and halting amounts', () {
    expect(validateRate(''), 'Enter the rate');
    expect(validateRate('0'), 'Rate must be more than 0');
    expect(validateRate('abc'), 'Numbers only, e.g. 38500');
    expect(validateRate('38,500'), isNull);
    expect(validateRate('38500.505'), 'Numbers only, e.g. 38500');
    expect(validateRate('100000001'), 'Too large (max ₹1,00,00,000)');
    expect(validateHalting('', '38500'), isNull);
    expect(validateHalting('1500', '38500'), isNull);
    expect(validateHalting('40000', '38500'), 'Should be less than the rate');
    expect(validateHalting('x', '38500'), 'Numbers only, e.g. 2000');
  });

  test('terms: only known placeholders', () {
    expect(
      validateTerms('Valid until {valid_until}.\nHalting {halting}.'),
      isNull,
    );
    expect(
      validateTerms('Valid until {valid_untill}.'),
      startsWith('Unknown placeholder {valid_untill}'),
    );
  });

  test('duplicate rate rows match regardless of case and spaces', () {
    expect(
      rowKey('Chakan', 'Hosur', '19 LPT'),
      rowKey(' chakan ', 'HOSUR', '19  LPT'),
    );
    expect(
      rowKey('Chakan', 'Hosur', '19 LPT') == rowKey('Chakan', 'Hosur', '32 FT'),
      isFalse,
    );
  });

  test('Excel: a Quotations sheet and a Rates sheet', () {
    final bytes = buildQuotationsWorkbook([_q()]);
    expect(bytes, isNotNull);
    final book = Excel.decodeBytes(bytes!);
    expect(book.tables.keys, containsAll(['Quotations', 'Rates']));

    final qs = book.tables['Quotations']!;
    expect(qs.maxRows, 2);
    String at(Sheet s, int r, String header, List<String> headers) =>
        s.rows[r][headers.indexOf(header)]?.value.toString() ?? '';
    expect(
      at(qs, 0, 'Contact Mobile', quotationSheetHeaders),
      'Contact Mobile',
    );
    expect(
      at(qs, 1, 'Quotation No.', quotationSheetHeaders),
      'VLP/TRAN/2026-27/005',
    );
    expect(at(qs, 1, 'Quotation Date', quotationSheetHeaders), '21-12-2026');
    expect(at(qs, 1, 'Query Status', quotationSheetHeaders), 'Follow-up');
    expect(at(qs, 1, 'Contact Mobile', quotationSheetHeaders), '98765 43210');
    // Two rate rows: one line each, in the quotation's order.
    expect(at(qs, 1, 'Rate (Rs)', quotationSheetHeaders), '38,500\n1,04,000');
    expect(at(qs, 1, 'Halting / day (Rs)', quotationSheetHeaders), '1,500\n-');
    expect(
      at(qs, 1, 'Route', quotationSheetHeaders),
      'Chakan → Hosur\nChakan → Pantnagar',
    );
    // Columns taken off on 22 Dec 2026.
    for (final gone in [
      'Subject',
      'Rate Rows',
      'Designation',
      'Created By',
      'Sent To',
      'Reminders',
    ]) {
      expect(quotationSheetHeaders, isNot(contains(gone)));
    }

    final rs = book.tables['Rates']!;
    expect(rs.maxRows, 3);
    expect(at(rs, 1, 'To / Destination', rateSheetHeaders), 'Hosur');
    expect(at(rs, 1, 'Rate (Rs)', rateSheetHeaders), '38500');
    expect(at(rs, 1, 'Halting / day (Rs)', rateSheetHeaders), '1500');
    expect(at(rs, 2, 'Sr.no.', rateSheetHeaders), '2');
    expect(at(rs, 2, 'Halting / day (Rs)', rateSheetHeaders), '');
  });

  test('Excel: one rate row gives plain numbers', () {
    final one = Quotation.fromJson({
      'id': 'q2',
      'number': 'VLP/TRAN/2026-27/011',
      'quotation_date': '2026-12-22',
      'customer_name': 'EIRICH INDIA PVT. LTD',
      'status': 'SENT',
      'lines': [
        {
          'from_city': 'CHAKAN',
          'to_city': 'SALEM',
          'vehicle_type': '32FT JCB ODC 10MT',
          'rate': '77000',
          'halting_charge': '2500',
        },
      ],
    });
    final row = quotationSheetRow(1, one);
    Object col(String h) => row[quotationSheetHeaders.indexOf(h)];
    expect(row.length, quotationSheetHeaders.length);
    expect(col('Route'), 'CHAKAN → SALEM');
    expect(col('Vehicle Type'), '32FT JCB ODC 10MT');
    expect(col('Rate (Rs)'), 77000.0);
    expect(col('Halting / day (Rs)'), 2500.0);
  });
}
