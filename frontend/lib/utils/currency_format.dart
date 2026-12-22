import 'package:intl/intl.dart';

/// Prices are already in Iraqi dinars; formatting never converts their value.
String formatIqd(num amount, {bool arabic = false}) =>
    '${NumberFormat('#,##0.###', arabic ? 'ar_EG' : 'en').format(amount)} د.ع';

String formatArabicNumber(num value) =>
    NumberFormat.decimalPattern('ar_EG').format(value);

/// Localizes digits in display labels while preserving decimal precision.
String arabicNumericLabel(String label) => label.replaceAllMapped(
  RegExp(r'[0-9]+(?:\.[0-9]+)?'),
  (match) => String.fromCharCodes(
    match[0]!.codeUnits.map((code) => code == 46 ? 0x66B : code + 0x630),
  ),
);
