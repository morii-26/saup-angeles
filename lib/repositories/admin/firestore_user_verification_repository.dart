import 'package:cloud_firestore/cloud_firestore.dart';
import '/services/clock/app_clock.dart';

import '/enum/verification_status.dart';
import '/models/admin/citizen_user_model.dart';
import '/models/admin/rejection_decision.dart';
import 'user_verification_repository.dart';

class FirestoreUserVerificationRepository
    implements UserVerificationRepository {
  final FirebaseFirestore _firestore;

  FirestoreUserVerificationRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  static const _userIdField = 'userID';

  /// A registration is complete only when it carries a non-blank `userID`.
  static bool _hasValidUserId(Map<String, dynamic> data) {
    final id = data[_userIdField];
    return id is String && id.trim().isNotEmpty;
  }

  @override
  Stream<List<CitizenUser>> watchUsers() {
    // Server side: `userID > ''` only matches docs whose `userID` is a
    // non-empty string, so missing, null and non-string values never arrive.
    // (Single-field range query: no composite index needed.)
    final query = _firestore
        .collection('users')
        .where(_userIdField, isGreaterThan: '');

    return query.snapshots().map((snapshot) {
      final users = snapshot.docs
          // Client side: also drop whitespace-only IDs the query lets through.
          .where((doc) => _hasValidUserId(doc.data()))
          .map((doc) => CitizenUser.fromMap(doc.data(), doc.id))
          .toList();

      // Newest registrations first; profiles without a date sink to the end.
      users.sort((a, b) {
        final x = a.createdAt, y = b.createdAt;
        if (x == null && y == null) return a.fullName.compareTo(b.fullName);
        if (x == null) return 1;
        if (y == null) return -1;
        return y.compareTo(x);
      });

      return users;
    });
  }

  @override
  Future<void> setVerified({
    required String uid,
    required bool isVerified,
    required String adminUid,
  }) {
    return _firestore.collection('users').doc(uid).update({
      UserVerificationFields.status: (isVerified
              ? VerificationStatusEnum.approved
              : VerificationStatusEnum.pending)
          .name,
      // verifiedAt/By stay: the audit-log Cloud Function reads verifiedBy.
      'verifiedAt': isVerified ? FieldValue.serverTimestamp() : FieldValue.delete(),
      'verifiedBy': isVerified ? adminUid : FieldValue.delete(),
      // Approved: stamp the review. Back to pending (un-approve, or revoking
      // a rejection): the review is cleared.
      ...(isVerified ? _reviewStamp(adminUid) : _reviewCleared()),
      // A fresh decision supersedes any earlier rejection.
      ..._clearedRejectionFields(),
    });
  }

  @override
  Future<void> rejectUser({
    required String uid,
    required RejectionDecision decision,
    required String adminUid,
  }) {
    return _firestore.collection('users').doc(uid).update({
      UserVerificationFields.status: VerificationStatusEnum.rejected.name,
      UserVerificationFields.rejectionCode: decision.code.name,
      // No empty strings in Firestore: a blank note removes the field.
      UserVerificationFields.rejectionReason:
          decision.notes.isEmpty ? FieldValue.delete() : decision.notes,
      UserVerificationFields.canResubmit: decision.canResubmit,
      ..._reviewStamp(adminUid),
      'verifiedAt': FieldValue.delete(),
      'verifiedBy': FieldValue.delete(),
      // Old-style rejection fields, superseded by reviewedAt/reviewedBy.
      'rejectedAt': FieldValue.delete(),
      'rejectedBy': FieldValue.delete(),
    });
  }

  /// Who made the decision and when. reviewedAt is ALWAYS epoch milliseconds
  /// (an int, never a Timestamp): the web dashboard and the mobile app both
  /// read it in that one format.
  Map<String, Object?> _reviewStamp(String adminUid) => {
        UserVerificationFields.reviewedAt:
            AppClock.realNow().millisecondsSinceEpoch,
        UserVerificationFields.reviewedBy: adminUid,
      };

  /// Back to pending: no decision, so no reviewer and no time. Written as
  /// explicit nulls (not field deletes) so both apps read the same "not
  /// reviewed" state.
  Map<String, Object?> _reviewCleared() => {
        UserVerificationFields.reviewedAt: null,
        UserVerificationFields.reviewedBy: null,
      };

  /// Deletes every rejection field (including the old rejectedAt/By).
  Map<String, Object?> _clearedRejectionFields() => {
        UserVerificationFields.rejectionCode: FieldValue.delete(),
        UserVerificationFields.rejectionReason: FieldValue.delete(),
        UserVerificationFields.canResubmit: FieldValue.delete(),
        'rejectedAt': FieldValue.delete(),
        'rejectedBy': FieldValue.delete(),
      };
}