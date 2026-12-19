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
  Future<({String subject, String terms})> defaults() async {
    final res = await _api.dio.get('/quotations/defaults');
    final d = (res.data['data'] as Map?) ?? const {};
    return (
      subject: (d['subject'] ?? '').toString(),
      terms: (d['terms'] ?? '').toString(),
    );
  }

  Map<String, dynamic> _body(Quotation q) => {
    'quotation_date': _ymd(q.date),
    'valid_until': q.validUntil == null ? null : _ymd(q.validUntil!),
    'customer_id': q.customerId,
    'customer_name': q.customerName.trim(),
    'customer_address': q.customerAddress.trim(),
    'contact_person': q.contactPerson.trim(),
    'subject': q.subject.trim(),
    'terms': q.terms,
    'signatory_name': q.signatoryName.trim(),
    'signatory_designation': q.signatoryDesignation.trim(),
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

  Future<Quotation> setStatus(String id, QuotationStatus s) async {
    final res = await _api.dio.patch(
      '/quotations/$id',
      data: {'status': s.code},
    );
    return Quotation.fromJson(
      (res.data['data'] as Map).cast<String, dynamic>(),
    );
  }

  Future<void> delete(String id) async {
    await _api.dio.delete('/quotations/$id');
  }
}
