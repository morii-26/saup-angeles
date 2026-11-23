import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '/enum/prank_dispute_status.dart';
import '/models/admin/prank_dispute_model.dart';

/// Reads and decides `prank_disputes` (see PrankDispute). Rules: only a Super
/// Admin or a Dispatcher of the station that holds the report may update, only
/// while pending, and only the review fields.
class FirestorePrankDisputeRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  FirestorePrankDisputeRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection('prank_disputes');

  /// Every dispute, pending first then newest first. Sorted here so the query
  /// needs no composite index.
  Stream<List<PrankDispute>> watchDisputes() {
    return _col.snapshots().map((snap) {
      final list = [
        for (final d in snap.docs) PrankDispute.fromMap(d.data(), d.id),
      ];

      list.sort((a, b) {
        if (a.isPending != b.isPending) return a.isPending ? -1 : 1;
        return (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0));
      });

      return list;
    });
  }

  /// One dispute, live. Null while none has been filed for [reportId]. A
  /// Dispatcher may only read the dispute of a report their station holds, so
  /// this reads the single document (a collection query would be refused).
  Stream<PrankDispute?> watchDispute(String reportId) {
    return _col.doc(reportId).snapshots().map((snap) {
      final data = snap.data();

      return snap.exists && data != null
          ? PrankDispute.fromMap(data, snap.id)
          : null;
    });
  }

  /// A Dispatcher approves or rejects a pending dispute. [note] is required
  /// (max 500). [reviewerName] is stored as `reviewedBy`; the account ID goes
  /// to `reviewedByUid` for the audit trail.
  Future<void> decideAsDispatcher(
    String reportId, {
    required PrankDisputeStatusEnum decision,
    required String note,
    required String reviewerName,
  }) async {
    final uid = _auth.currentUser?.uid;

    if (uid == null) throw StateError('Not signed in.');

    if (!decision.isDecided) {
      throw ArgumentError('A decision is approved or rejected.');
    }

    final trimmed = note.trim();
    final name = reviewerName.trim();

    if (trimmed.isEmpty) throw ArgumentError('A review note is required.');
    if (name.isEmpty) throw StateError('The reviewer has no name.');

    await _col.doc(reportId).update({
      'status': decision.value,
      'reviewedBy': name.length > 120 ? name.substring(0, 120) : name,
      'reviewedByUid': uid,
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewNote': trimmed.length > 500 ? trimmed.substring(0, 500) : trimmed,
    });
  }

  /// Super Admin: approves or rejects a pending dispute. [note] is optional
  /// (max 500).
  Future<void> decide(
    String reportId, {
    required bool approve,
    String? note,
  }) async {
    final uid = _auth.currentUser?.uid;

    if (uid == null) throw StateError('Not signed in.');

    final trimmed = note?.trim() ?? '';

    await _col.doc(reportId).update({
      'status': (approve
              ? PrankDisputeStatusEnum.approved
              : PrankDisputeStatusEnum.rejected)
          .value,
      'reviewedBy': uid,
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewNote': trimmed.isEmpty
          ? null
          : (trimmed.length > 500 ? trimmed.substring(0, 500) : trimmed),
    });
  }
}
