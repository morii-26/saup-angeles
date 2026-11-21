import 'package:cloud_firestore/cloud_firestore.dart';

import '/models/report_model.dart';
import 'prank_appeal_repository.dart';

class FirestorePrankAppealRepository implements PrankAppealRepository {
  final FirebaseFirestore _firestore;

  FirestorePrankAppealRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Stream<List<ReportModel>> watchReportsByUser(String uid) {
    // One equality filter needs no composite index; sorted here, newest first.
    return _firestore
        .collection('reports')
        .where('userID', isEqualTo: uid)
        .snapshots()
        .map((snapshot) {
      final reports = [
        for (final doc in snapshot.docs)
          ReportModel.fromMap(doc.data(), doc.id),
      ];

      reports.sort((a, b) => b.createdAt.compareTo(a.createdAt));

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
