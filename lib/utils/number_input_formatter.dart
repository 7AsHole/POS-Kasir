import 'package:flutter/services.dart';

/// Keeps numeric input readable with Indonesian thousands separators.
class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return TextEditingValue.empty;

    final formatted = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    final cursorDigits = newValue.text
        .substring(
          0,
          newValue.selection.extentOffset
              .clamp(0, newValue.text.length)
              .toInt(),
        )
        .replaceAll(RegExp(r'[^0-9]'), '')
        .length;
    var cursorOffset = cursorDigits;
    if (cursorDigits > 0) cursorOffset += (cursorDigits - 1) ~/ 3;

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(
        offset: cursorOffset.clamp(0, formatted.length).toInt(),
      ),
    );
  }
}
