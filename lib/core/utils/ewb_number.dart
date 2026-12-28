/// 12 digits; 14 for bills generated from 1 Jan 2027 (GSTN advisory, 4 Nov
/// 2026). Both stay valid: older bills keep their number.
const ewbMaxLength = 14;

/// Why [value] is not an e-way bill number, or null when it is one.
String? ewbNumberError(String value) {
  if (!RegExp(r'^\d*$').hasMatch(value)) return 'Digits only';
  if (value.length != 12 && value.length != 14) {
    return 'EWB must be 12 or 14 digits';
  }
  return null;
}
