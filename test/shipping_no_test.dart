// Endurance's Shipping No (3 Dec 2026): shown, required and printed only when
// the customer name contains "Endurance"; digits only, up to 10.
import 'package:flutter_test/flutter_test.dart';
import 'package:lr_management/features/lr/utils/shipping_no.dart';
import 'package:lr_management/shared/models/lr_models.dart';

void main() {
  test('every Endurance plant counts; other customers do not', () {
    for (final n in [
      'ENDURANCE TECHONLOGIES LTD E71',
      'ENDURANCE TECHNOLOGIES B1/3',
      'Endurance Technologies Ltd Sanand',
    ]) {
      expect(isEnduranceCustomer(n), isTrue, reason: n);
    }
    for (final n in ['RELIABLE AUTOTECH PVT. LTD. (PLANT-3)', '', null]) {
      expect(isEnduranceCustomer(n), isFalse, reason: '$n');
    }
  });

  test('required for Endurance, digits only up to 10', () {
    const e = 'ENDURANCE TECHONLOGIES LTD K120';
    expect(shippingNoError(e, ''), contains('Enter the Shipping No'));
    expect(shippingNoError(e, '3991091'), isNull);
    expect(shippingNoError(e, '1234567890'), isNull);
    expect(shippingNoError(e, '12345678901'), contains('up to 10'));
    expect(shippingNoError(e, '39A1'), contains('digits only'));
  });

  test('not used for other customers', () {
    expect(shippingNoError('VARROC ENGINEERING LTD-PN', ''), isNull);
  });

  test('read from the server', () {
    final lr = LorryReceipt.fromJson({
      'id': 'lr1',
      'number': 'LR/SBN/26-27/04000',
      'lr_date': '2026-12-03',
      'customer_name': 'ENDURANCE TECHONLOGIES LTD K120',
      'shipping_no': '3991091',
    });
    expect(lr.shippingNo, '3991091');
    expect(
      LorryReceipt.fromJson({'id': 'x', 'lr_date': '2026-12-03'}).shippingNo,
      '',
    );
  });
}
