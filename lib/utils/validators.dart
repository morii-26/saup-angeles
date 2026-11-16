import '/utils/coordinates.dart';
import '/utils/login_identifier.dart';

/// The one place form rules live. Every creation form (Dispatcher, Responder,
/// Partner Officer, Emergency Service) and the sign-in page use these, and the
/// Cloud Functions (functions/validation.js) repeat the same rules: the client
/// only saves a round trip, the server is the real boundary.
class Validators {
  Validators._();

  // ─── Email ────────────────────────────────────────────────────────────────

  /// Responders, dispatchers and Super Admins sign in with a login code. The
  /// server gives each a generated Auth address (MEDI0001 ->
  /// medi0001@responders.saupangeles.app, SADM0001 ->
  /// sadm0001@superadmin.saupangeles.app, DISP0001 ->
  /// disp0001@dispatcher.saupangeles.app). No real person may be given a
  /// contact email in these domains: it would collide with, or impersonate, a
  /// generated login. Mirrored in functions/validation.js.
  static const reservedLoginDomains = <String>[
    'responders.saupangeles.app',
    'dispatcher.saupangeles.app',
    'superadmin.saupangeles.app',
  ];

  /// Organisational domains staff (dispatchers) must use. EMPTY = any valid
  /// domain is accepted (gmail.com, agency.gov.ph, ...). To lock dispatcher
  /// accounts to your organisation, list the domains here AND in
  /// STAFF_EMAIL_DOMAINS in functions/validation.js, e.g.
  /// const ['angelescity.gov.ph'].
  static const staffAllowedDomains = <String>[];

  /// Well-known mistyped domains and what was probably meant. Catching these
  /// matters because the sign-in details are emailed to this address.
  static const _domainTypos = <String, String>{
    'gmial.com': 'gmail.com',
    'gmai.com': 'gmail.com',
    'gamil.com': 'gmail.com',
    'gnail.com': 'gmail.com',
    'gmail.con': 'gmail.com',
    'gmail.co': 'gmail.com',
    'gmail.cm': 'gmail.com',
    'gmail.om': 'gmail.com',
    'gmail.comm': 'gmail.com',
    'gmail.coom': 'gmail.com',
    'yaho.com': 'yahoo.com',
    'yahooo.com': 'yahoo.com',
    'yahoo.con': 'yahoo.com',
    'yahoo.co': 'yahoo.com',
    'hotmial.com': 'hotmail.com',
    'hotmail.con': 'hotmail.com',
    'hotmal.com': 'hotmail.com',
    'outlok.com': 'outlook.com',
    'outlook.con': 'outlook.com',
  };

  // local part: letters, digits and _ % + -, dots only BETWEEN them
  // domain: dot-separated labels (letters, digits, inner hyphens), TLD letters
  static final _emailPattern = RegExp(
    r'^[A-Za-z0-9_%+\-]+(\.[A-Za-z0-9_%+\-]+)*'
    r'@([A-Za-z0-9]([A-Za-z0-9\-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,24}$',
  );

  /// Syntax only. Used on the sign-in page, where the domain must NOT be
  /// restricted (existing accounts can use any address).
  static String? email(String? value) {
    final text = value?.trim() ?? '';

    if (text.isEmpty) return 'Email is required';

    if (text.length > 254) return 'That email address is too long';

    if (!_emailPattern.hasMatch(text) || text.split('@').first.length > 64) {
      return 'Enter a valid email address, for example name@gmail.com';
    }

    return null;
  }

  /// An address a real person receives mail at (a responder's or dispatcher's
  /// contact email): valid syntax, not a generated-login address, and not an
  /// obvious typo of a popular provider.
  static String? contactEmail(String? value) {
    final syntax = email(value);

    if (syntax != null) return syntax;

    final domain = value!.trim().toLowerCase().split('@').last;

    if (reservedLoginDomains
        .any((reserved) => domain == reserved || domain.endsWith('.$reserved'))) {
      return 'This domain is reserved for system logins. Use a real '
          'email address.';
    }

    final suggestion = _domainTypos[domain];

    if (suggestion != null) {
      return 'Did you mean @$suggestion?';
    }

    return null;
  }

  /// Dispatcher accounts: a contact email that also follows the organisation's
  /// domain rule ([staffAllowedDomains]) when one is configured.
  static String? staffEmail(String? value) {
    final problem = contactEmail(value);

    if (problem != null) return problem;

    if (staffAllowedDomains.isEmpty) return null;

    final domain = value!.trim().toLowerCase().split('@').last;

    if (!staffAllowedDomains.map((d) => d.toLowerCase()).contains(domain)) {
      return 'Use your organisation email (@${staffAllowedDomains.join(', @')})';
    }

    return null;
  }

  // ─── Passwords ────────────────────────────────────────────────────────────

  /// Shortest password the sign-in page will submit. This is Firebase's own
  /// floor (6), NOT the 8 used when passwords are created: Super Admin
  /// accounts are made in the Firebase console and a password reset can set a
  /// shorter one, and a stricter client check would lock those people out
  /// without adding any security (Firebase checks the real password).
  /// Raise it once every account is known to have 8+ characters.
  static const loginPasswordMinLength = 6;
  static const passwordMaxLength = 128;

  /// Sign-in password. Checked as typed, never trimmed (trimming would change
  /// the credential). Complexity is deliberately NOT checked here: see
  /// [loginPasswordMinLength]. It is enforced when a password is created
  /// ([temporaryPassword]).
  static String? loginPassword(String? value) {
    if (value == null || value.isEmpty) return 'Password is required';

    if (value.trim().isEmpty) return 'Password cannot be only spaces';

    if (value != value.trim()) {
      return 'Password cannot start or end with a space';
    }

    if (value.length < loginPasswordMinLength) {
      return 'Password must be at least $loginPasswordMinLength characters';
    }

    if (value.length > passwordMaxLength) return 'Password is too long';

    return null;
  }

  /// The sign-in box: an email address or a login code (SADM0001...).
  static String? loginIdentifier(String? value) =>
      LoginIdentifier.validate(value);

  /// Kept for older call sites. Prefer [loginPassword].
  static String? password(String? value) => loginPassword(value);

  /// A password being CREATED for someone. Mirrors checkTemporaryPassword() in
  /// functions/validation.js, which the Cloud Functions now enforce too.
  static String? temporaryPassword(String? value) {
    if (value == null || value.isEmpty) {
      return 'Temporary password is required';
    }

    if (value.length < 8) return 'Use at least 8 characters';

    if (value.length > passwordMaxLength) return 'Password is too long';

    if (RegExp(r'\s').hasMatch(value)) return 'No spaces allowed';

    if (!RegExp(r'[A-Z]').hasMatch(value) ||
        !RegExp(r'[a-z]').hasMatch(value) ||
        !RegExp(r'[0-9]').hasMatch(value)) {
      return 'Needs an uppercase letter, a lowercase letter and a number';
    }

    return null;
  }

  // ─── Text ─────────────────────────────────────────────────────────────────

  static final _controlChars = RegExp(r'[\u0000-\u001F\u007F]');

  /// Collapses runs of whitespace into single spaces and trims the ends. Use it
  /// on every value before it is sent or saved.
  static String clean(String? value) =>
      (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

  static String? requiredText(String? value, String label) {
    if (value == null || value.trim().isEmpty) {
      return '$label is required';
    }

    return null;
  }

  /// A required single-line text with length limits.
  static String? text(
    String? value,
    String label, {
    int min = 1,
    int max = 100,
  }) {
    final text = clean(value);

    if (text.isEmpty) return '$label is required';

    if (_controlChars.hasMatch(value!)) {
      return '$label has characters that are not allowed';
    }

    if (text.length < min) return '$label must be at least $min characters';

    if (text.length > max) return '$label must be $max characters or fewer';

    return null;
  }

  // letters (any language), then letters, accents, spaces . , ' -
  static final _namePattern = RegExp(r"^[\p{L}][\p{L}\p{M} .,'\-]*$", unicode: true);

  /// A person's name: 2-100 characters, letters, spaces and . , ' - only
  /// (no digits or symbols), at least two letters.
  static String? fullName(String? value) {
    final text = clean(value);

    if (text.isEmpty) return 'Full name is required';

    if (text.length < 2) return 'Enter the full name';

    if (text.length > 100) return 'Full name must be 100 characters or fewer';

    if (!_namePattern.hasMatch(text)) {
      return 'Use letters, spaces and . , \' - only';
    }

    if (RegExp(r'\p{L}', unicode: true).allMatches(text).length < 2) {
      return 'Enter the full name';
    }

    return null;
  }

  /// A station's name: 3-100 characters with at least one letter.
  static String? stationName(String? value) {
    final problem = text(value, 'Station name', min: 3, max: 100);

    if (problem != null) return problem;

    if (!RegExp(r'\p{L}', unicode: true).hasMatch(value!)) {
      return 'Station name must contain letters';
    }

    return null;
  }

  static String? address(String? value) => text(value, 'Address', min: 5, max: 250);

  /// A police badge number: letters, digits, - and /, up to 30.
  static String? badgeNumber(String? value) {
    final text = (value ?? '').trim();

    if (text.isEmpty) return 'Badge number is required';

    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9\-/]{0,29}$').hasMatch(text)) {
      return 'Use letters, numbers, - or / only (up to 30)';
    }

    return null;
  }

  // ─── Phone numbers (Philippines) ──────────────────────────────────────────

  /// Mobile: 11 digits starting 09 (09123456789). +63 9xx... is accepted and
  /// converted. Used for people: dispatchers, responders, partner officers.
  static String? mobilePhone(String? value) {
    final digits = PhoneNumber.normalize(value);

    if (digits == null) return 'Use digits only, for example 09123456789';

    if (digits.isEmpty) return 'Contact number is required';

    if (!PhoneNumber.isMobile(digits)) {
      return 'Enter an 11-digit mobile number starting with 09, '
          'for example 09123456789';
    }

    return null;
  }

  /// A station's contact: a mobile number, a landline with its area code
  /// (e.g. 0455551234 or 0288765432) or a short hotline (911, 117, 1555).
  static String? stationPhone(String? value) {
    final digits = PhoneNumber.normalize(value);

    if (digits == null) return 'Use digits only, for example 09123456789';

    if (digits.isEmpty) return 'Contact number is required';

    if (!PhoneNumber.isMobile(digits) &&
        !PhoneNumber.isLandline(digits) &&
        !PhoneNumber.isHotline(digits)) {
      return 'Enter a mobile (11 digits, 09...), a landline with area code '
          '(9-10 digits) or a hotline (3-4 digits)';
    }

    return null;
  }

  /// Kept for older call sites. People use [mobilePhone], stations
  /// [stationPhone].
  static String? phone(String? value) => stationPhone(value);

  // ─── Station ID ───────────────────────────────────────────────────────────

  /// Station ID = the Firestore document ID of an `emergencyServices` doc.
  /// Convention: 2-10 capital letters, a hyphen, a 2-3 digit number
  /// (ACPO-04, BFP-01, ACDRRMO-02). Dispatcher accounts point at it. [taken]
  /// are the IDs already in use; the match ignores case so "acpo-04" cannot
  /// sit next to "ACPO-04". Also enforced by firestore.rules.
  static String? stationId(String? value, {Iterable<String> taken = const []}) {
    final text = (value ?? '').trim().toUpperCase();

    if (text.isEmpty) return 'Station ID is required';

    if (!RegExp(r'^[A-Z]{2,10}-[0-9]{2,3}$').hasMatch(text)) {
      return 'Use letters, a hyphen, then 2-3 digits (e.g. ACPO-04)';
    }

    if (taken.any((id) => id.toUpperCase() == text)) {
      return '"$text" is already used by another station';
    }

    return null;
  }

  // ─── Coordinates ──────────────────────────────────────────────────────────

  static String? latitude(String? value) {
    final lat = parseCoordinate(value);

    if (lat == null) return 'Enter a latitude, e.g. 15.1450';
    if (lat < -90 || lat > 90) return 'Latitude must be -90 to 90';

    return null;
  }

  static String? longitude(String? value) {
    final lng = parseCoordinate(value);

    if (lng == null) return 'Enter a longitude, e.g. 120.5880';
    if (lng < -180 || lng > 180) return 'Longitude must be -180 to 180';

    return null;
  }
}

/// Philippine phone numbers, reduced to one canonical form (digits only,
/// leading 0). Forms store and send THIS, so the database never holds
/// "+63 912-345-6789" next to "09123456789".
abstract final class PhoneNumber {
  /// The canonical digits, '' for blank input, or null when the text holds
  /// anything but digits, spaces, ( ) - and a leading +. "+63..." and "63..."
  /// become "0...".
  static String? normalize(String? raw) {
    final text = (raw ?? '').trim();

    if (text.isEmpty) return '';

    if (!RegExp(r'^\+?[0-9()\-\s]+$').hasMatch(text)) return null;

    var digits = text.replaceAll(RegExp(r'[^0-9]'), '');

    if (text.startsWith('+')) {
      if (!digits.startsWith('63')) return null;

      digits = '0${digits.substring(2)}';
    } else if (digits.startsWith('63') && digits.length == 12) {
      digits = '0${digits.substring(2)}';
    }

    return digits;
  }

  static bool isMobile(String digits) => RegExp(r'^09[0-9]{9}$').hasMatch(digits);

  static bool isLandline(String digits) =>
      RegExp(r'^0[2-8][0-9]{7,8}$').hasMatch(digits);

  static bool isHotline(String digits) => RegExp(r'^[0-9]{3,4}$').hasMatch(digits);
}
