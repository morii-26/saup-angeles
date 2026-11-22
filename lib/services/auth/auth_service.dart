import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '/models/admin/admin_model.dart';
import '/models/user_model.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  Stream<User?> authStateChanges() {
    return _auth.authStateChanges();
  }

  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    // The email is normalised (trimmed, lower-cased: addresses are not
    // case-sensitive and Firebase stores them lower-case). The password is
    // sent EXACTLY as typed: trimming it would change the credential.
    return await _auth.signInWithEmailAndPassword(
      email: email.trim().toLowerCase(),
      password: password,
    );
  }

  Future<UserModel?> getCurrentUser() async {
    final firebaseUser = _auth.currentUser;

    if (firebaseUser == null) {
      return null;
    }

    final doc = await _firestore
        .collection('dispatcher')
        .doc(firebaseUser.uid)
        .get();

    if (!doc.exists || doc.data() == null) {
      return null;
    }

    return UserModel.fromMap(doc.data()!, doc.id);
  }

  /// Returns the Super Admin profile for the signed-in user, or null if they
  /// are not one. Super Admins live in `superAdmins/{uid}` and must have
  /// `role == "superAdmin"`. They live in a collection
  /// clients cannot write, so a document there can only come from the
  /// console or the Admin SDK.
  Future<AdminModel?> getCurrentAdmin() async {
    final firebaseUser = _auth.currentUser;

    if (firebaseUser == null) {
      return null;
    }

    final doc = await _firestore
        .collection('superAdmins')
        .doc(firebaseUser.uid)
        .get();

    if (!doc.exists || doc.data() == null) {
      return null;
    }

    final admin = AdminModel.fromMap(doc.data()!, doc.id);

    // A document without one of the two admin roles is not a Super Admin
    // account: the primary (kSuperAdminRole) or a sub-role account
    // (kSuperAdminSubRole, whose tabs follow its privileges). This mirrors
    // isAnyAdmin() in firestore.rules, so the UI never opens a dashboard
    // whose data the rules would then refuse.
    if (!admin.isPrimary && !admin.isSubRole) {
      return null;
    }

    return admin;
  }

  Future<void> signOut() async {
    await _auth.signOut();
  }
}
