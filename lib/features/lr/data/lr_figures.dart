import '../../../core/utils/json_parse.dart';

/// How many LRs there are under one name (a route, a vehicle, a customer).
typedef LrCount = ({String name, int lrs, double? freight});

/// What the Reports screen shows (GET /lrs/figures): sums over every LR the
/// user may see, made by the server. An amount the user may not see is null.
class LrFigures {
  const LrFigures({
    this.lrs = 0,
    this.lrsToday = 0,
    this.inTransit = 0,
    this.totalFreight,
    this.advanceReceived,
    this.pendingFreight,
    this.vistarMargin,
    this.routes = const [],
    this.vehicles = const [],
    this.consignors = const [],
    this.creators = const [],
  });

  final int lrs;
  final int lrsToday;
  final int inTransit;
  final double? totalFreight;
  final double? advanceReceived;
  final double? pendingFreight;
  final double? vistarMargin;
  final List<LrCount> routes;
  final List<LrCount> vehicles;
  final List<LrCount> consignors;
  final List<({String id, String name})> creators;

  factory LrFigures.fromJson(Map<String, dynamic> json) {
    List<LrCount> counts(String key) => [
      for (final e in (json[key] as List? ?? const []).whereType<Map>())
        (
          name: '${e['name'] ?? ''}',
          lrs: asInt(e['lr_count']),
          freight: asDoubleOrNull(e['total_freight']),
        ),
    ];
    return LrFigures(
      lrs: asInt(json['lr_count']),
      lrsToday: asInt(json['lrs_today']),
      inTransit: asInt(json['in_transit']),
      totalFreight: asDoubleOrNull(json['total_freight']),
      advanceReceived: asDoubleOrNull(json['advance_received']),
      pendingFreight: asDoubleOrNull(json['pending_freight']),
      vistarMargin: asDoubleOrNull(json['vistar_margin']),
      routes: counts('routes'),
      vehicles: counts('vehicles'),
      consignors: counts('consignors'),
      creators: [
        for (final e
            in (json['creators'] as List? ?? const []).whereType<Map>())
          (id: '${e['id']}', name: '${e['name'] ?? ''}'),
      ],
    );
  }
}

/// The totals of Accounts & Billing (GET /lrs/payments-summary), over the LRs
/// sent for payment. Null: the user may not see the amounts.
class PaymentsSummary {
  const PaymentsSummary({
    this.lrs = 0,
    this.advanceReceived,
    this.pendingBalance,
    this.awaitingAdvance,
    this.advancePaid,
    this.fullyPaid,
  });

  final int lrs;
  final double? advanceReceived;
  final double? pendingBalance;
  final int? awaitingAdvance;
  final int? advancePaid;
  final int? fullyPaid;

  factory PaymentsSummary.fromJson(Map<String, dynamic> json) {
    int? count(String key) => json[key] == null ? null : asInt(json[key]);
    return PaymentsSummary(
      lrs: asInt(json['lr_count']),
      advanceReceived: asDoubleOrNull(json['advance_received']),
      pendingBalance: asDoubleOrNull(json['pending_balance']),
      awaitingAdvance: count('awaiting_advance'),
      advancePaid: count('advance_paid'),
      fullyPaid: count('fully_paid'),
    );
  }
}
