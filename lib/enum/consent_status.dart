/// Guardian-consent state of a minor's account, stored as a string in
/// `users/{uid}.consentStatus` (enum `.name`).
enum ConsentStatusEnum {
  /// Not a minor account (adults, and every account that never had a
  /// guardian flow).
  notRequired,

  /// A minor account waiting for the guardian's answer.
  pending,

  /// The guardian approved.
  approved,

  /// The guardian declined, or consent was withdrawn.
  revoked
  ;

  /// Lenient read of the stored value; never throws, never returns null.
  /// Missing, blank or unknown values read as [notRequired], so a document
  /// the mobile app has not touched is never shown as a minor account.
  static ConsentStatusEnum parse(Object? raw) {
    if (raw is String) {
      final wanted = raw.trim().toLowerCase();

      for (final status in values) {
        if (status.name.toLowerCase() == wanted) return status;
      }
    }

    return notRequired;
  }

  String get label => switch (this) {
        notRequired => 'Not required',
        pending => 'Consent pending',
        approved => 'Consent approved',
        revoked => 'Consent revoked',
      };
}
