import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '/models/admin/prank_dispute_model.dart';

/// Reads and decides `prank_disputes` (see PrankDispute). Rules: only a Super
/// Admin may update, only while pending, and only the four review fields.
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

  /// Approves or rejects a pending dispute. [note] is optional (max 500).
  Future<void> decide(
    String reportId, {
    required bool approve,
    String? note,
  }) async {
    final uid = _auth.currentUser?.uid;

    if (uid == null) throw StateError('Not signed in.');

    final trimmed = note?.trim() ?? '';

    await _col.doc(reportId).update({
      'status': approve ? PrankDispute.approved : PrankDispute.rejected,
      'reviewedBy': uid,
      'reviewedAt': FieldValue.serverTimestamp(),
      'reviewNote': trimmed.isEmpty
          ? null
          : (trimmed.length > 500 ? trimmed.substring(0, 500) : trimmed),
    });
  }
}
