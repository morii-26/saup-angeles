/// What a person typed in the sign-in box: an email address, or an
/// 8-character login code (four letters and four digits, e.g. SADM0001).
///
/// Firebase Auth only signs in with an email, so every login code has a fixed
/// Auth address derived from it (SADM0001 -> sadm0001@superadmin.saupangeles.app).
/// The server builds the same address when it creates the account
/// (functions/bootstrap.js, loginEmailFor); the two must stay identical.
///
///   SADM####  Super Admin
///   MEDI####  Medical dispatcher
///   POLI####  Police dispatcher
///   FIRE####  Fire dispatcher
///   DISP####  Dispatcher (older accounts, made before the service prefixes)
///
/// Accounts made before login codes existed keep signing in with their email.
/// Responders use the same MEDI/POLI/FIRE prefixes in the mobile app, but
/// their Auth addresses are on a different domain, so a responder code typed
/// here simply fails to sign in.
class LoginIdentifier {
  /// The text to show back in the field: the email in lower case, or the code
  /// in capitals.
  final String display;

  /// The address passed to Firebase Auth.
  final String authEmail;

  final bool isCode;

  const LoginIdentifier._({
    required this.display,
    required this.authEmail,
    required this.isCode,
  });

  /// code prefix -> Auth email domain.
  static const _codeDomains = <String, String>{
    'SADM': 'superadmin.saupangeles.app',
    'MEDI': 'dispatcher.saupangeles.app',
    'POLI': 'dispatcher.saupangeles.app',
    'FIRE': 'dispatcher.saupangeles.app',
    'DISP': 'dispatcher.saupangeles.app',
  };

  static final _code = RegExp(r'^([A-Za-z]{4})([0-9]{4})$');

  // Same syntax rule as Validators.email (kept here so this file stands alone).
  static final _email = RegExp(
    r'^[A-Za-z0-9_%+\-]+(\.[A-Za-z0-9_%+\-]+)*'
    r'@([A-Za-z0-9]([A-Za-z0-9\-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,24}$',
  );

  /// The cleaned-up identifier, or null when [raw] is neither a valid email
  /// nor a dashboard login code.
  static LoginIdentifier? tryParse(String? raw) {
    final text = (raw ?? '').trim();

    if (text.isEmpty) return null;

    if (text.contains('@')) {
      if (text.length > 254 || !_email.hasMatch(text)) return null;

      final email = text.toLowerCase();

      return LoginIdentifier._(display: email, authEmail: email, isCode: false);
    }

    final match = _code.firstMatch(text);

    if (match == null) return null;

    final prefix = match.group(1)!.toUpperCase();
    final domain = _codeDomains[prefix];

    if (domain == null) return null;

    final code = '$prefix${match.group(2)}';

    return LoginIdentifier._(
      display: code,
      authEmail: '${code.toLowerCase()}@$domain',
      isCode: true,
    );
  }

  /// Form validator for the sign-in box.
  static String? validate(String? value) {
    final text = (value ?? '').trim();

    if (text.isEmpty) return 'Enter your email or login code';

    if (tryParse(text) != null) return null;

    if (text.contains('@')) {
      return 'Enter a valid email address, for example name@gmail.com';
    }

    return 'Enter your email, or your login code: 4 letters then 4 digits '
        '(for example MEDI0001)';
  }
}
