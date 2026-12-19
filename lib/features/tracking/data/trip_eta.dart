/// Expected arrival for a running trip (server: trackingController.etaOf).
/// The server stretches road times for a loaded truck and allows 1 h before it
/// calls a trip late.
class TripEta {
  final DateTime? etaAt;
  final double? remainingKm;
  final int? remainingMin;
  final DateTime? plannedArrivalAt;
  final int lateByMin;

  const TripEta({
    this.etaAt,
    this.remainingKm,
    this.remainingMin,
    this.plannedArrivalAt,
    this.lateByMin = 0,
  });

  bool get late => lateByMin > 0;

  static TripEta? fromJson(Object? j) {
    if (j is! Map) return null;
    DateTime? dt(Object? v) =>
        v == null ? null : DateTime.tryParse(v.toString())?.toLocal();
    final eta = dt(j['eta_at']);
    if (eta == null) return null;
    return TripEta(
      etaAt: eta,
      remainingKm: (j['remaining_km'] as num?)?.toDouble(),
      remainingMin: (j['remaining_min'] as num?)?.toInt(),
      plannedArrivalAt: dt(j['planned_arrival_at']),
      lateByMin: (j['late_by_min'] as num?)?.toInt() ?? 0,
    );
  }
}

/// "45 min", "2 hr 20 min", "1 day 3 hr"
String minutesLabel(int minutes) {
  // Read in days / hours / minutes, not a bare count of minutes ("1116 min"
  // was hard to read, 18 Dec 2026): 45 min · 3 hr 12 min · 1 day 3 hr.
  // Past a day the minutes are dropped; they add nothing at that scale.
  final total = minutes < 0 ? 0 : minutes;
  final d = total ~/ (24 * 60);
  final h = (total % (24 * 60)) ~/ 60;
  final m = total % 60;
  if (d > 0) {
    final days = d == 1 ? '1 day' : '$d days';
    return h == 0 ? days : '$days $h hr';
  }
  if (h == 0) return '$m min';
  return m == 0 ? '$h hr' : '$h hr $m min';
}
