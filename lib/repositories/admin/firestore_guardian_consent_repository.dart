import 'package:cloud_firestore/cloud_firestore.dart';

import '/models/admin/citizen_user_model.dart';
import 'guardian_consent_repository.dart';

class FirestoreGuardianConsentRepository implements GuardianConsentRepository {
  final FirebaseFirestore _firestore;

  FirestoreGuardianConsentRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Future<void> resetSendLimit(String uid) {
    // The only field this write may touch; the rules enforce that.
    return _firestore
        .collection('users')
        .doc(uid)
        .update({GuardianConsentFields.sendCount: 0});
  }
}
