/// Guardian consent, from the Super Admin's side.
///
/// The consent process itself (sending the guardian's email, recording the
/// answer) runs outside the dashboard. The dashboard only reads minors'
/// consent data (from the users stream) and can do one thing: reset a
/// minor's email send counter once it has hit the limit.
abstract class GuardianConsentRepository {
  /// Sets `users/{uid}.consentSendCount` back to 0.
  ///
  /// Allowed by firestore.rules only for a Super Admin, only while the count
  /// is at the limit (5) and only to 0. FirebaseException propagates so the
  /// ViewModel can read its `.code`.
  Future<void> resetSendLimit(String uid);
}
