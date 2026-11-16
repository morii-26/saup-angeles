/// Review state of a citizen account, stored as a string in
/// `users/{uid}.verificationStatus` (enum `.name`).
enum VerificationStatusEnum {
  pending,
  approved,
  rejected
  ;

  /// Lenient read of the stored value; never throws, never returns null.
  ///
  /// Documents written before this enum existed are still understood: the
  /// old word "verified" and a legacy boolean `true` both read as
  /// [approved]. Anything else (missing, unknown, `false`) reads as
  /// [pending].
  static VerificationStatusEnum parse(Object? raw) {
    if (raw is bool) return raw ? approved : pending;

    if (raw is String) {
      switch (raw.trim().toLowerCase()) {
        case 'approved':
        case 'verified':
          return approved;
        case 'rejected':
          return rejected;
      }
    }

    return pending;
  }
}