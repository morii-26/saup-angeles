import '/enum/verification_status.dart';

/// A `users` account found by name (or looked up by contact number). [uid] is
/// the Firestore document ID, the same value reports store in `userID`. It is
/// kept only to link the report to the account and is never searched or shown.
class ReporterMatch {
  final String uid;
  final String fullName;

  /// The number on the account ('' when it has none).
  final String contactNumber;

  /// The account's review state, read from the same `users` document as the
  /// rest of the match, so a name pick, an ID pick and a contact-number lookup
  /// all carry it. A missing or unknown value reads as pending (see
  /// [VerificationStatusEnum.parse]), so an account is never treated as
  /// verified by accident.
  final VerificationStatusEnum verificationStatus;

  const ReporterMatch({
    required this.uid,
    required this.fullName,
    this.contactNumber = '',
    this.verificationStatus = VerificationStatusEnum.pending,
  });

  /// Only an approved account is verified. Pending and rejected are not.
  bool get isVerified => verificationStatus == VerificationStatusEnum.approved;

  /// What the search box shows once this account is picked: the name, or the
  /// contact number for an account with no name on file (so the box is never
  /// left blank next to a linked reporter). The user ID is never shown.
  String get displayLabel => fullName.trim().isNotEmpty
      ? fullName
      : (contactNumber.trim().isNotEmpty ? contactNumber : 'Registered user');
}
