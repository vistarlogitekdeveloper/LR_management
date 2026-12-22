import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/masters/widgets/master_page.dart';

void main() {
  final rows = [
    const MasterRow(id: 'a', cells: ['Truck 10', '1,200', 'pune']),
    const MasterRow(id: 'b', cells: ['truck 9', '300', '']),
    const MasterRow(id: 'c', cells: ['Truck 10', '45', 'Aurangabad']),
  ];
  List<String> ids(List<MasterRow> l) => [for (final r in l) r.id];

  test('numbers sort as numbers, commas allowed', () {
    expect(ids(sortMasterRows(rows, 1, true)), ['c', 'b', 'a']);
    expect(ids(sortMasterRows(rows, 1, false)), ['a', 'b', 'c']);
  });

  test('text ignores case and ties keep the original order', () {
    expect(ids(sortMasterRows(rows, 0, true)), ['a', 'c', 'b']);
  });

  test('blank cells go last both ways', () {
    expect(ids(sortMasterRows(rows, 2, true)), ['c', 'a', 'b']);
    expect(ids(sortMasterRows(rows, 2, false)), ['a', 'c', 'b']);
  });
}
