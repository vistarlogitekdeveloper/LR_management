import 'dart:convert';
import 'dart:typed_data';

import '../../../core/network/api_client.dart';
import 'quotation_models.dart';

/// /quotations (backend routes/quotationRoutes.js).
class QuotationRepository {
  QuotationRepository(this._api);
  final ApiClient _api;

  static String _ymd(DateTime d) => d.toIso8601String().substring(0, 10);

  Future<List<Quotation>> list({String? q, QuotationStatus? status}) async {
    final res = await _api.dio.get(
      '/quotations',
      queryParameters: {
        if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
        if (status != null) 'status': status.code,
      },
    );
    final rows = (res.data['data'] as List?) ?? const [];
    return rows
        .map((e) => Quotation.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Future<Quotation> get(String id) async {
    final res = await _api.dio.get('/quotations/$id');
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  /// The default subject and the nine agreed terms for a new quotation.
  Future<({String subject, String terms, String reminder})> defaults() async {
    final res = await _api.dio.get('/quotations/defaults');
    final d = (res.data['data'] as Map?) ?? const {};
    return (
      subject: (d['subject'] ?? '').toString(),
      terms: (d['terms'] ?? '').toString(),
      reminder: (d['reminder'] ?? '').toString(),
    );
  }

  /// Signatories of earlier quotations, most recently used first.
  Future<List<Signatory>> signatories() async {
    final res = await _api.dio.get('/quotations/signatories');
    return ((res.data['data'] as List?) ?? const [])
        .map((e) => Signatory.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  Map<String, dynamic> _body(Quotation q) => {
    'quotation_date': _ymd(q.date),
    'valid_until': q.validUntil == null ? null : _ymd(q.validUntil!),
    'customer_id': q.customerId,
    'customer_name': q.customerName.trim(),
    'customer_address': q.customerAddress.trim(),
    'contact_person': q.contactPerson.trim(),
    'contact_mobile': q.contactMobile.trim(),
    'subject': q.subject.trim(),
    'terms': q.terms,
    'signatory_name': q.signatoryName.trim(),
    'signatory_designation': q.signatoryDesignation.trim(),
    'signatory_mobile': q.signatoryMobile.trim(),
    'customer_email': q.customerEmail.trim(),
    'payment_days': q.paymentDays,
    'lines': [for (final l in q.lines) l.toJson()],
  };

  Future<Quotation> create(Quotation q) async {
    final res = await _api.dio.post('/quotations', data: _body(q));
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  Future<Quotation> update(Quotation q) async {
    final res = await _api.dio.patch('/quotations/${q.id}', data: _body(q));
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  /// Won / No Result with a remark; can be changed later (history kept).
  Future<Quotation> setResult(
    String id, {
    required QuotationStatus status,
    required String remark,
  }) async {
    final res = await _api.dio.post(
      '/quotations/$id/result',
      data: {'status': status.code, 'remark': remark.trim()},
    );
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  /// Draft / Sent only; a result goes through [setResult].
  Future<Quotation> setStatus(String id, QuotationStatus s) async {
    final res = await _api.dio.patch(
      '/quotations/$id',
      data: {'status': s.code},
    );
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  /// E-mails the PDF to the customer from VTMS (replies go to the sender,
  /// who is CC'd with the commercial desk). Returns the updated quotation.
  Future<Quotation> send(
    String id, {
    required List<String> to,
    List<String> cc = const [],
    required String subject,
    required String body,
    required Uint8List pdf,
    required String filename,
  }) async {
    final res = await _api.dio.post(
      '/quotations/$id/send',
      data: {
        'to': to,
        'cc': cc,
        'subject': subject,
        'body': body,
        'pdf_base64': base64Encode(pdf),
        'filename': filename,
      },
    );
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  /// Reminder to the same addresses, in the same mail thread, with the rates
  /// in the body and the PDF again.
  Future<Quotation> remind(
    String id, {
    required String body,
    Uint8List? pdf,
    String? filename,
  }) async {
    final res = await _api.dio.post(
      '/quotations/$id/remind',
      data: {
        'body': body,
        if (pdf != null) 'pdf_base64': base64Encode(pdf),
        'filename': ?filename,
      },
    );
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  Future<void> delete(String id) async {
    await _api.dio.delete('/quotations/$id');
  }
}
