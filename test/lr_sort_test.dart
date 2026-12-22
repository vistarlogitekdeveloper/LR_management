import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/lr/screens/lr_list_screen.dart';
import 'package:lr_management/shared/models/lr_models.dart';

// Tapping a column header in the LR list sorts every loaded LR, not just the
// rows on screen; equal values keep the server's newest-first order.
void main() {
  LorryReceipt lr(String id, String date, String consignor, double freight) =>
      LorryReceipt.fromJson({
        'id': id,
        'number': 'LR/PUN/26-27/$id',
        'lr_date': date,
        'freight': freight,
        'consignor': {'id': 'c$id', 'name': consignor},
      });

  final lrs = [
    lr('00003', '2026-12-20', 'beta', 500),
    lr('00001', '2026-12-22', 'Alpha', 900),
    lr('00002', '2026-12-21', 'alpha', 100),
  ];
  List<String> ids(List<LorryReceipt> l) => [for (final x in l) x.id];

  test('by LR number, both ways', () {
    expect(ids(sortLrs(lrs, LrSort.number, true)), ['00001', '00002', '00003']);
    expect(ids(sortLrs(lrs, LrSort.number, false)), [
      '00003',
      '00002',
      '00001',
    ]);
  });

  test('by date and by freight', () {
    expect(ids(sortLrs(lrs, LrSort.date, true)), ['00003', '00002', '00001']);
    expect(ids(sortLrs(lrs, LrSort.freight, false)), [
      '00001',
      '00003',
      '00002',
    ]);
  });

  test('names ignore case; ties keep the original order', () {
    expect(ids(sortLrs(lrs, LrSort.consignor, true)), [
      '00001',
      '00002',
      '00003',
    ]);
  });

  test('does not change the list it was given', () {
    sortLrs(lrs, LrSort.number, true);
    expect(ids(lrs), ['00003', '00001', '00002']);
  });
}
