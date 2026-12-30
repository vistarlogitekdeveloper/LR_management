import 'package:intl/intl.dart';

/// Customer transportation quotation (backend migration 305,
/// /quotations). Numbered `VLP/TRAN/FY/001`; the PDF is built in the app
/// (widgets/quotation_pdf.dart).
/// Draft -> Sent -> Won or No Result (22 Dec 2026). A result is set with a
/// remark and can be changed later; every change is kept.
enum QuotationStatus {
  draft('DRAFT', 'Draft'),
  sent('SENT', 'Sent'),
  won('WON', 'Won'),
  noResult('NO_RESULT', 'No Result');

  const QuotationStatus(this.code, this.label);
  final String code;
  final String label;

  /// Won / No Result: set only with a remark.
  bool get isResult => this == won || this == noResult;

  static const results = [won, noResult];

  static QuotationStatus fromCode(String? c) => QuotationStatus.values
      .firstWhere((s) => s.code == c, orElse: () => QuotationStatus.draft);
}

/// One Won / No Result entry in a quotation's history.
class QuotationResult {
  final QuotationStatus status;
  final String remark;
  final String byName;
  final DateTime? at;

  const QuotationResult({
    required this.status,
    required this.remark,
    this.byName = '',
    this.at,
  });

  factory QuotationResult.fromJson(Map<String, dynamic> j) {
    final by = j['createdBy'];
    final at = j['created_at'] ?? j['createdAt'];
    return QuotationResult(
      status: QuotationStatus.fromCode(j['status'] as String?),
      remark: (j['remark'] ?? '').toString(),
      byName: by is Map ? (by['name'] ?? '').toString() : '',
      at: at == null ? null : DateTime.tryParse('$at'),
    );
  }
}

/// One vehicle- and route-wise rate row.
class QuotationLine {
  final String fromCity;
  final String toCity;
  final String routeNote;
  final String tripsPerMonth;
  final String tripsPerYear;
  final String zone;
  final String vehicleType;
  final double rate;

  /// Halting per day after 24 h for this vehicle type (null = not quoted);
  /// term 7 lists these.
  final double? haltingCharge;

  const QuotationLine({
    this.fromCity = '',
    this.toCity = '',
    this.routeNote = '',
    this.tripsPerMonth = '',
    this.tripsPerYear = '',
    this.zone = '',
    this.vehicleType = '',
    this.rate = 0,
    this.haltingCharge,
  });

  factory QuotationLine.fromJson(Map<String, dynamic> j) => QuotationLine(
    fromCity: (j['from_city'] ?? '').toString(),
    toCity: (j['to_city'] ?? '').toString(),
    routeNote: (j['route_note'] ?? '').toString(),
    tripsPerMonth: (j['trips_per_month'] ?? '').toString(),
    tripsPerYear: (j['trips_per_year'] ?? '').toString(),
    zone: (j['zone'] ?? '').toString(),
    vehicleType: (j['vehicle_type'] ?? '').toString(),
    rate: double.tryParse('${j['rate'] ?? 0}') ?? 0,
    haltingCharge: j['halting_charge'] == null
        ? null
        : double.tryParse('${j['halting_charge']}'),
  );

  Map<String, dynamic> toJson() => {
    'from_city': fromCity.trim(),
    'to_city': toCity.trim(),
    'route_note': routeNote.trim(),
    'trips_per_month': tripsPerMonth.trim(),
    'trips_per_year': tripsPerYear.trim(),
    'zone': zone.trim(),
    'vehicle_type': vehicleType.trim(),
    'rate': rate,
    'halting_charge': haltingCharge,
  };

  /// "Hosur (route note: 15 trips)" as the PDF prints the destination.
  String get toWithNote => routeNote.trim().isEmpty
      ? toCity
      : '$toCity (route note: ${routeNote.trim()})';
}

/// A signatory used on an earlier quotation, suggested on the next one.
class Signatory {
  final String name;
  final String designation;
  final String mobile;
  const Signatory({
    required this.name,
    this.designation = '',
    this.mobile = '',
  });

  factory Signatory.fromJson(Map<String, dynamic> j) => Signatory(
    name: (j['name'] ?? '').toString(),
    designation: (j['designation'] ?? '').toString(),
    mobile: (j['mobile'] ?? '').toString(),
  );

  /// "Manager Commercial · 98765 43210"
  String get detail =>
      [designation, mobile].where((s) => s.trim().isNotEmpty).join(' · ');
}

class Quotation {
  final String id;
  final String number;
  final DateTime date;
  final DateTime? validUntil;
  final String? customerId;
  final String customerName;
  final String customerAddress;
  final String contactPerson;

  /// The contact person's mobile (migration 308); printed under the name.
  final String contactMobile;
  final String subject;
  final String terms;
  final QuotationStatus status;
  final String signatoryName;
  final String signatoryDesignation;

  /// The signatory's contact number (migration 363); printed with the name.
  final String signatoryMobile;

  /// Where "Email to customer" sends it (comma-separated).
  final String customerEmail;

  /// Credit period for term 8: 7, 15 or 30 days.
  final int paymentDays;
  final DateTime? sentAt;
  final String sentTo;

  /// Reminders sent in the e-mail thread, and when the last went.
  final int reminderCount;
  final DateTime? lastReminderAt;
  final int version;
  final int lineCount;
  final String createdByName;

  /// The current result's remark, when and by whom (migration 309), and
  /// every result set so far, newest first.
  final String resultRemark;
  final DateTime? resultAt;
  final String resultByName;
  final List<QuotationResult> results;
  final List<QuotationLine> lines;

  const Quotation({
    this.id = '',
    this.number = '',
    required this.date,
    this.validUntil,
    this.customerId,
    this.customerName = '',
    this.customerAddress = '',
    this.contactPerson = '',
    this.contactMobile = '',
    this.subject = '',
    this.terms = '',
    this.status = QuotationStatus.draft,
    this.signatoryName = '',
    this.signatoryDesignation = '',
    this.signatoryMobile = '',
    this.customerEmail = '',
    this.paymentDays = 30,
    this.sentAt,
    this.sentTo = '',
    this.reminderCount = 0,
    this.lastReminderAt,
    this.version = 0,
    this.lineCount = 0,
    this.createdByName = '',
    this.resultRemark = '',
    this.resultAt,
    this.resultByName = '',
    this.results = const [],
    this.lines = const [],
  });

  static DateTime? _d(Object? v) =>
      v == null || '$v'.isEmpty ? null : DateTime.tryParse('$v');

  factory Quotation.fromJson(Map<String, dynamic> j) {
    final lines = ((j['lines'] as List?) ?? const [])
        .map((e) => QuotationLine.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    final by = j['createdBy'];
    return Quotation(
      id: (j['id'] ?? '').toString(),
      number: (j['number'] ?? '').toString(),
      date: _d(j['quotation_date']) ?? DateTime.now(),
      validUntil: _d(j['valid_until']),
      customerId: j['customer_id'] as String?,
      customerName: (j['customer_name'] ?? '').toString(),
      customerAddress: (j['customer_address'] ?? '').toString(),
      contactPerson: (j['contact_person'] ?? '').toString(),
      contactMobile: (j['contact_mobile'] ?? '').toString(),
      subject: (j['subject'] ?? '').toString(),
      terms: (j['terms'] ?? '').toString(),
      status: QuotationStatus.fromCode(j['status'] as String?),
      signatoryName: (j['signatory_name'] ?? '').toString(),
      signatoryDesignation: (j['signatory_designation'] ?? '').toString(),
      signatoryMobile: (j['signatory_mobile'] ?? '').toString(),
      customerEmail: (j['customer_email'] ?? '').toString(),
      paymentDays: (j['payment_days'] as num?)?.toInt() ?? 30,
      sentAt: _d(j['sent_at']),
      sentTo: (j['sent_to'] ?? '').toString(),
      reminderCount: (j['reminder_count'] as num?)?.toInt() ?? 0,
      lastReminderAt: _d(j['last_reminder_at']),
      version: (j['version'] as num?)?.toInt() ?? 0,
      lineCount: (j['line_count'] as num?)?.toInt() ?? lines.length,
      createdByName: by is Map ? (by['name'] ?? '').toString() : '',
      resultRemark: (j['result_remark'] ?? '').toString(),
      resultAt: _d(j['result_at']),
      resultByName: j['resultBy'] is Map
          ? ((j['resultBy'] as Map)['name'] ?? '').toString()
          : '',
      results: ((j['results'] as List?) ?? const [])
          .map(
            (e) => QuotationResult.fromJson((e as Map).cast<String, dynamic>()),
          )
          .toList(),
      lines: lines,
    );
  }

  /// The PDF's Contact Person cell: the name, and the mobile on its own line.
  String get contactBlock {
    final name = contactPerson.trim();
    final mobile = contactMobile.trim();
    if (mobile.isEmpty) return name;
    return name.isEmpty ? 'Mobile: $mobile' : '$name\nMobile: $mobile';
  }

  /// Term 7's halting list from the rate rows: each vehicle type once, with
  /// its charge per day, e.g. "14 Feet – ₹2,000; 10 Feet – ₹1,500".
  String get haltingText {
    final seen = <String>{};
    final parts = <String>[];
    for (final l in lines) {
      final type = l.vehicleType.trim();
      final charge = l.haltingCharge;
      if (type.isEmpty || charge == null || charge <= 0) continue;
      if (!seen.add(type.toLowerCase())) continue;
      parts.add('$type – ₹${_inr.format(charge.round())}');
    }
    return parts.isEmpty ? 'as applicable' : parts.join('; ');
  }

  static final _inr = NumberFormat.decimalPattern('en_IN');

  /// The terms as numbered points, with {valid_until}, {halting} and
  /// {payment_days} filled in.
  List<String> termLines(String validUntilText) => terms
      .split('\n')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .map(
        (t) => t
            .replaceAll('{valid_until}', validUntilText)
            .replaceAll('{halting}', haltingText)
            .replaceAll('{payment_days}', '$paymentDays'),
      )
      .toList();
}
