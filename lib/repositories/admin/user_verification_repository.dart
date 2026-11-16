import '/models/admin/citizen_user_model.dart';
import '/models/admin/rejection_decision.dart';

abstract class UserVerificationRepository {
  /// Live list of citizen/reporter profiles that have a valid `userID`.
  /// Incomplete registration stubs (missing, null or blank `userID`) are
  /// left out.
  Stream<List<CitizenUser>> watchUsers();

  /// Sets `verificationStatus` (approved, or back to pending when revoking)
  /// and records who did it and when (verifiedAt/By and reviewedAt/By).
  /// Approving clears any earlier rejection; revoking clears the audit
  /// fields.
  Future<void> setVerified({
    required String uid,
    required bool isVerified,
    required String adminUid,
  });

  /// Marks the account as rejected and stores the rejection code, the
  /// admin's note, whether the user may resubmit, and who/when reviewed.
  Future<void> rejectUser({
    required String uid,
    required RejectionDecision decision,
    required String adminUid,
  });
}