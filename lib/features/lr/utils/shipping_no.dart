/// Endurance's Shipping No on the LR (3 Dec 2026; backend migration 296,
/// utils/shippingNo.js). Endurance prints it on its tax invoice and wants it
/// on the LR, so the field shows, is required and prints only when the
/// customer name contains "Endurance" (any plant). Digits only, up to 10.
bool isEnduranceCustomer(String? customerName) =>
    RegExp('endurance', caseSensitive: false).hasMatch(customerName ?? '');

/// The message for a bad or missing Shipping No, or null when it is fine.
/// Not an Endurance customer → always null (the field is not used).
String? shippingNoError(String? customerName, String? value) {
  if (!isEnduranceCustomer(customerName)) return null;
  final v = (value ?? '').trim();
  if (v.isEmpty) return 'Enter the Shipping No from the Endurance invoice.';
  if (!RegExp(r'^\d{1,10}$').hasMatch(v)) {
    return 'Shipping No must be digits only, up to 10.';
  }
  return null;
}
