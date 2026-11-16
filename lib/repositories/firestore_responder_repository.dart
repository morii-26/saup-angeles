import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '/models/responder_model.dart';
import 'responder_repository.dart';

class FirestoreResponderRepository implements ResponderRepository {
  final FirebaseFirestore _firestore;

  FirestoreResponderRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Stream<ResponderModel?> watchResponder(String id) {
    return _firestore
        .collection('responders')
        .doc(id)
        .snapshots()
        .map((snapshot) {
      final data = snapshot.data();

      // A missing document has no data.
      if (data == null) return null;

      try {
        return ResponderModel.fromMap(data, snapshot.id);
      } catch (e) {
        // One malformed document (e.g. an unknown role) should read as "no
        // profile", not take the tracking dialog down.
        debugPrint('[RESPONDERS] Could not read ${snapshot.id}: $e');
        return null;
      }
    });
  }
}
