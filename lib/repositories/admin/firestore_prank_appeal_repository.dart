import 'package:cloud_firestore/cloud_firestore.dart';

import '/models/report_model.dart';
import 'prank_appeal_repository.dart';

class FirestorePrankAppealRepository implements PrankAppealRepository {
  final FirebaseFirestore _firestore;

  FirestorePrankAppealRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Stream<List<ReportModel>> watchFlaggedReports(String uid) {
    // Two equality filters need no composite index. Newest flag first.
    return _firestore
        .collection('reports')
        .where('userID', isEqualTo: uid)
        .where('isPrank', isEqualTo: true)
        .snapshots()
        .map((snapshot) {
      final reports = [
        for (final doc in snapshot.docs)
          ReportModel.fromMap(doc.data(), doc.id),
      ];

      reports.sort((a, b) {
        final left = a.prankFlaggedAt ?? a.createdAt;
        final right = b.prankFlaggedAt ?? b.createdAt;

        return right.compareTo(left);
      });

      return reports;
    });
  }

  @override
  Future<void> liftLock(String uid) {
    // Exactly the keys the rules allow; any other key is permission-denied.
    return _firestore.collection('users').doc(uid).update({
      'isDeactivated': false,
      'deactivatedAt': null,
      'deactivationReason': FieldValue.delete(),
      'prankStrikeCount': FieldValue.delete(),
      'prankStrikes': FieldValue.delete(),
      'reportingBanned': false,
      'reportingSuspendedUntil': null,
      'prankWarningAt': FieldValue.delete(),
      'prankWarningMessage': FieldValue.delete(),
      'prankStrikeResetAt': FieldValue.serverTimestamp(),
    });
  }
}
