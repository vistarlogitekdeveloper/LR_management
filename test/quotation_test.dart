// Customer quotations (19 Dec 2026): model, terms, amounts and the PDF.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/quotations/data/quotation_models.dart';
import 'package:lr_management/features/quotations/data/quotation_validators.dart';
import 'package:lr_management/features/quotations/screens/quotation_editor_screen.dart';
import 'package:lr_management/features/quotations/widgets/quotation_pdf.dart';

const _terms =
    'All quoted rates are exclusive of GST. GST at the applicable rate (currently 18%) shall be charged extra.\n'
    'Halting: Up to 24 hours free from vehicle reporting. Thereafter, halting charges shall apply per day as follows: {halting}.\n'
    'Payment terms: {payment_days} days credit from the date of invoice.\n'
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
  'contact_mobile': '98765 43210',
  'subject': 'Quotation for Transportation Services',
  'terms': _terms,
  'status': 'SENT',
  'payment_days': 15,
  'customer_email': 'buyer@acme.in',
  'signatory_name': 'Sagar Sasane',
  'signatory_designation': 'Manager Commercial',
  'signatory_mobile': '90000 00001',
  'lines': [
    {
      'from_city': 'Ranjangaon',
      'to_city': 'Pantnagar',
      'trips_per_month': '10',
      'trips_per_year': '120',
      'zone': 'North',
      'vehicle_type': '32’ Container – 16 MT',
      'rate': '104000.00',
      'halting_charge': '3500.00',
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
      'halting_charge': '1500',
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
    expect(t, hasLength(4));
    expect(
      t[1],
      contains(
        'per day as follows: 32’ Container – 16 MT – ₹3,500; 19’ LPT – 7.2 MT – ₹1,500.',
      ),
    );
    expect(t[2], 'Payment terms: 15 days credit from the date of invoice.');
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

  test('contact mobile: printed under the name, checked like a phone', () {
    expect(sample().contactMobile, '98765 43210');
    expect(
      sample().contactBlock,
      'Mr. Rao / Logistics Manager\nMobile: 98765 43210',
    );
    final noMobile = Quotation(
      date: DateTime(2026, 12, 21),
      contactPerson: 'Mr. Rao',
    );
    expect(noMobile.contactBlock, 'Mr. Rao');
    final onlyMobile = Quotation(
      date: DateTime(2026, 12, 21),
      contactMobile: '9876543210',
    );
    expect(onlyMobile.contactBlock, 'Mobile: 9876543210');
    for (final ok in [
      '',
      '9876543210',
      '+91 98765 43210',
      '98765-43210, 99887 76655',
    ]) {
      expect(isPhoneList(ok), isTrue, reason: ok);
    }
    for (final bad in ['call me', '12345', '98765 43210, 123']) {
      expect(isPhoneList(bad), isFalse, reason: bad);
    }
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
      'halting_charge': 1500.0,
    });
  });

  test('the PDF builds (and is saved when QUOTE_PDF_OUT is set)', () async {
    final bytes = await buildQuotationPdf(sample());
    expect(bytes.length, greaterThan(2000));
    final out = Platform.environment['QUOTE_PDF_OUT'];
    if (out != null && out.isNotEmpty) File(out).writeAsBytesSync(bytes);
  });

  test('no halting entered: term 7 reads "as applicable"', () {
    final q = Quotation(
      date: DateTime(2026, 12, 21),
      lines: const [QuotationLine(vehicleType: '14 Feet', rate: 15500)],
    );
    expect(q.haltingText, 'as applicable');
  });

  test('each vehicle type is listed once in term 7', () {
    final q = Quotation(
      date: DateTime(2026, 12, 21),
      lines: const [
        QuotationLine(vehicleType: '14 Feet', haltingCharge: 2000),
        QuotationLine(vehicleType: '14 feet', haltingCharge: 2500),
        QuotationLine(vehicleType: '10Feet', haltingCharge: 1500),
      ],
    );
    expect(q.haltingText, '14 Feet – ₹2,000; 10Feet – ₹1,500');
  });

  test('the e-mail: addresses, subject and body', () {
    expect(splitEmails(' a@x.in, b@y.in; c@z.in '), [
      'a@x.in',
      'b@y.in',
      'c@z.in',
    ]);
    expect(isEmail('buyer@acme.in'), isTrue);
    expect(isEmail('buyer@acme'), isFalse);
    final q = sample();
    expect(defaultMailSubject(q), contains('VLP/TRAN/2026-27/001'));
    final body = defaultMailBody(q, senderName: 'Sagar Sasane');
    expect(body, startsWith('Dear Mr. Rao,'));
    expect(
      body,
      contains('quotation VLP/TRAN/2026-27/001 dated 18 December 2026'),
    );
    expect(body, contains('valid until 31 March 2027'));
    // The server puts the rates table after this paragraph.
    expect(body, contains('The rates are given below.\n\n'));
    expect(body, contains('Sagar Sasane'));
  });

  test('the reminder wording and the sent / reminder line', () {
    expect(defaultReminderBody, startsWith("Dear Sir/Ma'am,"));
    expect(
      defaultReminderBody,
      contains('most competitive transportation rates below'),
    );
    final q = Quotation.fromJson({
      'id': 'q2',
      'number': 'VLP/TRAN/2026-27/002',
      'quotation_date': '2026-12-21',
      'status': 'SENT',
      'sent_at': '2026-12-21T06:30:00Z',
      'sent_to': 'buyer@acme.in',
      'reminder_count': 2,
      'last_reminder_at': '2026-12-23T06:30:00Z',
    });
    expect(
      sentLine(q),
      'Status: Sent · e-mailed 21 December 2026 to buyer@acme.in · 2 reminders (last 23 December 2026)',
    );
    expect(sentLine(sample().copyWithNoSend()), 'Status: Sent');
  });

  test('the reminder is signed like the quotation mail, and only once', () {
    const sign = 'Warm regards,\nSagar Sasane\nVistar Logitek Private Limited';
    final unsigned = Quotation(date: DateTime(2026, 12, 30));
    final body = signedReminder(
      defaultReminderBody,
      unsigned,
      senderName: 'Sagar Sasane',
    );
    expect(body, endsWith('Thank you.\n\n$sign'));
    expect(mailSignature(unsigned, senderName: 'Sagar Sasane'), sign);
    // Already signed (e.g. by the server's wording): left as it is.
    expect(signedReminder(body, unsigned, senderName: 'Someone Else'), body);
    // No name on the account: still the company.
    expect(
      signedReminder('Hello', unsigned),
      'Hello\n\nWarm regards,\nVistar Logitek Private Limited',
    );
  });

  test('the signatory signs both mails, with designation and contact no.', () {
    Quotation by({String designation = '', String mobile = ''}) => Quotation(
      date: DateTime(2026, 12, 30),
      signatoryName: ' Asha Rao ',
      signatoryDesignation: designation,
      signatoryMobile: mobile,
    );
    const sign =
        'Warm regards,\nAsha Rao\nManager Commercial\n'
        'Vistar Logitek Private Limited\nContact No.: 90000 00001';
    final q = by(designation: 'Manager Commercial', mobile: '90000 00001');
    expect(defaultMailBody(q, senderName: 'Someone Else'), endsWith(sign));
    expect(
      signedReminder(defaultReminderBody, q, senderName: 'Someone Else'),
      endsWith('Thank you.\n\n$sign'),
    );
    // Older quotations have no contact no.: no empty line for it.
    expect(
      mailSignature(by()),
      'Warm regards,\nAsha Rao\nVistar Logitek Private Limited',
    );
  });
}

extension on Quotation {
  Quotation copyWithNoSend() => Quotation(date: date, status: status);
}
