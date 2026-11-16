/// Every form a Philippine mobile number is likely to be stored in, so the
/// `users` lookup finds "0917 123 4567" whether the account holds
/// `09171234567`, `639171234567` or `+639171234567`.
///
/// Anything that doesn't look like a PH mobile number is returned as typed
/// (trimmed) plus its digits-only form.
Set<String> contactNumberVariants(String input) {
  final typed = input.trim();
  final digits = typed.replaceAll(RegExp(r'\D'), '');

  if (digits.isEmpty) return const {};

  String? national; // 10 digits, starts with 9

  if (digits.length == 12 && digits.startsWith('63')) {
    national = digits.substring(2);
  } else if (digits.length == 11 && digits.startsWith('0')) {
    national = digits.substring(1);
  } else if (digits.length == 10 && digits.startsWith('9')) {
    national = digits;
  }

  if (national == null) return {typed, digits};

  return {typed, '0$national', '63$national', '+63$national', national};
}

/// Enough digits to be worth a lookup (landlines are allowed).
bool looksLikePhoneNumber(String input) =>
    input.replaceAll(RegExp(r'\D'), '').length >= 7;