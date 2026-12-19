/// Customer transportation quotation (backend migration 305,
/// /quotations). Numbered `VLP/TRAN/FY/001`; the PDF is built in the app
/// (widgets/quotation_pdf.dart).
enum QuotationStatus {
  draft('DRAFT', 'Draft'),
  sent('SENT', 'Sent'),
  accepted('ACCEPTED', 'Accepted'),
  rejected('REJECTED', 'Rejected');

  const QuotationStatus(this.code, this.label);
  final String code;
  final String label;

  static QuotationStatus fromCode(String? c) => QuotationStatus.values
      .firstWhere((s) => s.code == c, orElse: () => QuotationStatus.draft);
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

  const QuotationLine({
    this.fromCity = '',
    this.toCity = '',
    this.routeNote = '',
    this.tripsPerMonth = '',
    this.tripsPerYear = '',
    this.zone = '',
    this.vehicleType = '',
    this.rate = 0,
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
  };

  /// "Hosur (route note: 15 trips)" as the PDF prints the destination.
  String get toWithNote => routeNote.trim().isEmpty
      ? toCity
      : '$toCity (route note: ${routeNote.trim()})';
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
  final String subject;
  final String terms;
  final QuotationStatus status;
  final String signatoryName;
  final String signatoryDesignation;
  final int version;
  final int lineCount;
  final String createdByName;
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
    this.subject = '',
    this.terms = '',
    this.status = QuotationStatus.draft,
    this.signatoryName = '',
    this.signatoryDesignation = '',
    this.version = 0,
    this.lineCount = 0,
    this.createdByName = '',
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
      subject: (j['subject'] ?? '').toString(),
      terms: (j['terms'] ?? '').toString(),
      status: QuotationStatus.fromCode(j['status'] as String?),
      signatoryName: (j['signatory_name'] ?? '').toString(),
      signatoryDesignation: (j['signatory_designation'] ?? '').toString(),
      version: (j['version'] as num?)?.toInt() ?? 0,
      lineCount: (j['line_count'] as num?)?.toInt() ?? lines.length,
      createdByName: by is Map ? (by['name'] ?? '').toString() : '',
      lines: lines,
    );
  }

  /// The terms as numbered points, with {valid_until} filled in.
  List<String> termLines(String validUntilText) => terms
      .split('\n')
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .map((t) => t.replaceAll('{valid_until}', validUntilText))
      .toList();
}
