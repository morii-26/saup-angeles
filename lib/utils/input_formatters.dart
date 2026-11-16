import 'package:flutter/services.dart';

/// Keystroke filters for the forms. They are a convenience only: the
/// validators and the server still check everything.
abstract final class AppInputFormatters {
  /// No spaces at all (emails, passwords), with a length cap.
  static List<TextInputFormatter> noSpaces({int max = 254}) => [
        FilteringTextInputFormatter.deny(RegExp(r'\s')),
        LengthLimitingTextInputFormatter(max),
      ];

  /// One line of text: no line breaks, no leading space, capped length.
  static List<TextInputFormatter> singleLine({int max = 100}) => [
        FilteringTextInputFormatter.deny(RegExp(r'[\r\n\t]')),
        _NoLeadingSpace(),
        LengthLimitingTextInputFormatter(max),
      ];

  /// Digits, spaces, ( ) - and a leading +.
  static List<TextInputFormatter> phone({int max = 20}) => [
        FilteringTextInputFormatter.allow(RegExp(r'[0-9+()\-\s]')),
        LengthLimitingTextInputFormatter(max),
      ];

  /// Station IDs: capital letters, digits and hyphen only.
  static List<TextInputFormatter> stationId() => [
        FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\-]')),
        _UpperCase(),
        LengthLimitingTextInputFormatter(14),
      ];
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

class _NoLeadingSpace extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.startsWith(' ')) return oldValue;

    return newValue;
  }
}
