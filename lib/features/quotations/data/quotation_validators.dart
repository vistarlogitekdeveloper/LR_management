// Field checks for the quotation editor (21 Dec 2026). Each returns null when
// the value is fine, otherwise the message shown under the field. The server
// (vistar_CRM quotationController) enforces the same limits.

/// Largest rate / halting charge accepted: ₹1 crore / ₹10 lakh.
const maxQuotationRate = 10000000.0;
const maxHaltingCharge = 1000000.0;

/// Placeholders the terms may use; anything else in {braces} is a typo.
const termPlaceholders = {'valid_until', 'halting', 'payment_days'};

final _hasLetter = RegExp(r'[A-Za-z]');

String? _text(
  String? v, {
  required String what,
  bool required = false,
  int min = 0,
  int max = 200,
  bool needsLetter = false,
}) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return required ? 'Enter the $what' : null;
  if (s.length < min) return '${_cap(what)} is too short';
  if (s.length > max) return 'At most $max characters';
  if (needsLetter && !_hasLetter.hasMatch(s)) {
    return '${_cap(what)} must have letters';
  }
  return null;
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String? validateCustomerName(String? v) => _text(
  v,
  what: 'customer name',
  required: true,
  min: 2,
  max: 200,
  needsLetter: true,
);

String? validateCustomerAddress(String? v) =>
    _text(v, what: 'customer address', required: true, min: 5, max: 2000);

String? validateContactPerson(String? v) =>
    _text(v, what: 'contact person', max: 200, needsLetter: true);

/// Empty, or phone digits with spaces, +, -, /, ( ) and commas; each number
/// has 10 to 13 digits. The server allows the same characters.
bool isPhoneList(String s) {
  final v = s.trim();
  if (v.isEmpty) return true;
  if (v.length > 40) return false;
  if (!RegExp(r'^[0-9+()\-\s/,]+$').hasMatch(v)) return false;
  return v
      .split(RegExp(r'[,/]'))
      .map((n) => n.replaceAll(RegExp(r'[^0-9]'), ''))
      .every((d) => d.length >= 10 && d.length <= 13);
}

String? validateContactMobile(String? v) => isPhoneList(v ?? '')
    ? null
    : 'Enter a 10-digit mobile (comma between two numbers)';

String? validateSubject(String? v) =>
    _text(v, what: 'subject', required: true, min: 5, max: 300);

String? validateSignatoryName(String? v) {
  final err = _text(
    v,
    what: 'signatory name',
    required: true,
    min: 2,
    max: 120,
  );
  if (err != null) return err;
  return RegExp(r"^[A-Za-z][A-Za-z .'\-]*$").hasMatch(v!.trim())
      ? null
      : 'Letters, spaces and dots only';
}

String? validateSignatoryDesignation(String? v) => _text(
  v,
  what: 'designation',
  required: true,
  min: 2,
  max: 120,
  needsLetter: true,
);

String? validateSignatoryMobile(String? v) => (v ?? '').trim().isEmpty
    ? 'Enter the contact number'
    : validateContactMobile(v);

/// Comma / semicolon / space separated addresses → list, blanks dropped.
List<String> splitEmails(String s) => s
    .split(RegExp(r'[,;\s]+'))
    .map((e) => e.trim())
    .where((e) => e.isNotEmpty)
    .toList();

bool isEmail(String s) =>
    RegExp(r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$').hasMatch(s);

/// Optional on the form ("Email to customer" asks for it); when given, every
/// address must be valid and the list fit in 500 characters.
String? validateCustomerEmail(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return null;
  if (s.length > 500) return 'At most 500 characters';
  final bad = splitEmails(s).where((e) => !isEmail(e)).toList();
  return bad.isEmpty ? null : 'Not a valid e-mail: ${bad.first}';
}

/// Valid Until is required and cannot be before the quotation date.
String? validateValidUntil(DateTime date, DateTime? validUntil) {
  if (validUntil == null) return 'Pick the Valid Until date';
  final d = DateTime(date.year, date.month, date.day);
  final v = DateTime(validUntil.year, validUntil.month, validUntil.day);
  if (v.isBefore(d)) return 'Cannot be before the quotation date';
  return null;
}

String? validateCity(String? v, String what) =>
    _text(v, what: what, required: true, min: 2, max: 120, needsLetter: true);

String? validateRouteNote(String? v) => _text(v, what: 'route note', max: 200);

/// Trips: a whole number (1–99,999) or words such as "As required".
String? validateTrips(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return null;
  if (s.length > 40) return 'At most 40 characters';
  final n = int.tryParse(s.replaceAll(',', ''));
  if (n != null) return n < 1 || n > 99999 ? 'Between 1 and 99,999' : null;
  if (RegExp(r'^\d').hasMatch(s) || !_hasLetter.hasMatch(s)) {
    return 'A whole number, or text like "As required"';
  }
  return null;
}

/// Trips / Year cannot be fewer than Trips / Month when both are numbers.
String? validateTripsYear(String? year, String? month) {
  final err = validateTrips(year);
  if (err != null) return err;
  final y = int.tryParse((year ?? '').replaceAll(',', '').trim());
  final m = int.tryParse((month ?? '').replaceAll(',', '').trim());
  if (y != null && m != null && y < m) return 'Less than Trips / Month';
  return null;
}

String? validateZone(String? v) =>
    _text(v, what: 'zone', max: 40, needsLetter: true);

String? validateVehicleType(String? v) => _text(
  v,
  what: 'vehicle type',
  required: true,
  min: 2,
  max: 120,
  needsLetter: true,
);

double? parseAmount(String? v) =>
    double.tryParse((v ?? '').replaceAll(',', '').trim());

bool _twoDecimals(String s) =>
    RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s.replaceAll(',', '').trim());

String? validateRate(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Enter the rate';
  final n = parseAmount(s);
  if (n == null || !_twoDecimals(s)) return 'Numbers only, e.g. 38500';
  if (n <= 0) return 'Rate must be more than 0';
  if (n > maxQuotationRate) return 'Too large (max ₹1,00,00,000)';
  return null;
}

/// Optional; when given, 0–₹10 lakh and less than the row's rate.
String? validateHalting(String? v, String? rate) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return null;
  final n = parseAmount(s);
  if (n == null || !_twoDecimals(s)) return 'Numbers only, e.g. 2000';
  if (n > maxHaltingCharge) return 'Too large (max ₹10,00,000)';
  final r = parseAmount(rate);
  if (r != null && r > 0 && n >= r) return 'Should be less than the rate';
  return null;
}

/// A rate row's key: the same route and vehicle twice is a mistake.
String rowKey(String from, String to, String vehicle) => [
  from,
  to,
  vehicle,
].map((s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')).join('|');

/// Terms: required, each line at most 1,000 characters, only the known
/// {placeholders}, 8,000 characters in all.
String? validateTerms(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Enter at least one term';
  if (s.length > 8000) return 'At most 8,000 characters';
  final lines = s.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
  for (final l in lines) {
    if (l.length > 1000) return 'A term is longer than 1,000 characters';
  }
  for (final m in RegExp(r'\{([^}]*)\}').allMatches(s)) {
    if (!termPlaceholders.contains(m.group(1))) {
      return 'Unknown placeholder {${m.group(1)}}. Use {valid_until}, {halting} or {payment_days}';
    }
  }
  return null;
}
