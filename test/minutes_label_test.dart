// Route and ETA times read in days / hours / minutes (18 Dec 2026), not a
// bare count of minutes ("1116 min").
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/tracking/data/trip_eta.dart';

void main() {
  test('minutes, hours and days', () {
    expect(minutesLabel(0), '0 min');
    expect(minutesLabel(45), '45 min');
    expect(minutesLabel(60), '1 hr');
    expect(minutesLabel(192), '3 hr 12 min');
    expect(minutesLabel(1116), '18 hr 36 min');
    expect(minutesLabel(1440), '1 day');
    expect(minutesLabel(1529), '1 day 1 hr');
    expect(minutesLabel(2000), '1 day 9 hr');
    expect(minutesLabel(3 * 1440 + 5 * 60 + 40), '3 days 5 hr');
    expect(minutesLabel(-5), '0 min');
  });
}
