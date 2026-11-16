import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '/models/session/active_session.dart';
import 'session_repository.dart';

class FirestoreSessionRepository implements SessionRepository {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  FirestoreSessionRepository({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  /// The dashboard's own marker, `sessions/{uid}_web`. The mobile app keeps
  /// `sessions/{uid}`. They are separate so a login that is both a citizen and
  /// a dispatcher can be signed in on the phone and on the dashboard at once.
  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      _firestore.collection('sessions').doc('${uid}_web');

  @override
  Future<void> claim({required String uid, required String sessionId}) async {
    // A full overwrite (set, not merge): the `sessions` rule accepts exactly
    // these three fields.
    final data = <String, dynamic>{
      'sessionId': sessionId,
      'platform': 'web',
      'updatedAt': FieldValue.serverTimestamp(),
    };

    final user = _auth.currentUser;

    // Same precaution as the audit logger: have a valid token ready before
    // Firestore evaluates the rules for a write made right after sign-in.
    await user?.getIdToken();

    try {
      await _doc(uid).set(data);
    } on FirebaseException catch (e) {
      if (e.code != 'permission-denied' && e.code != 'unauthenticated') {
        rethrow;
      }

      debugPrint('[SESSION] claim got ${e.code}; retrying once');
      await user?.getIdToken(true);
      await _doc(uid).set(data);
    }
  }

  @override
  Stream<ActiveSession?> watch(String uid) {
    return _doc(uid).snapshots().map(
          (snapshot) => ActiveSession.fromMap(
            snapshot.data(),
            isFromCache: snapshot.metadata.isFromCache,
          ),
        );
  }
}
