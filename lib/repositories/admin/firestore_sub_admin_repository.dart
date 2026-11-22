import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '/models/admin/admin_model.dart';
import '/models/admin/admin_privilege.dart';
import '/models/admin/sub_admin_account_model.dart';
import '/repositories/admin/sub_admin_repository.dart';

class FirestoreSubAdminRepository implements SubAdminRepository {
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  FirestoreSubAdminRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instance;

  @override
  Stream<List<SubAdminAccount>> watchSubAdmins() {
    // The role filter is what firestore.rules check: the primary Super Admin
    // may read sub-role documents, and only those, from `superAdmins`.
    return _firestore
        .collection('superAdmins')
        .where('role', isEqualTo: kSuperAdminSubRole)
        .snapshots()
        .map((snapshot) {
      final accounts = snapshot.docs
          .map((doc) => SubAdminAccount.tryFromMap(doc.data(), doc.id))
          .whereType<SubAdminAccount>()
          .toList();

      // Sorted here: no composite index needed and the list is small.
      accounts.sort(
        (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
      );

      return accounts;
    });
  }

  @override
  Future<CreateSubAdminResult> createSubAdmin(NewSubAdminInput input) async {
    final result = await _functions.httpsCallable('createSubAdmin').call({
      'fullName': input.fullName,
      'email': input.email,
      'contactNumber': input.contactNumber,
      'temporaryPassword': input.temporaryPassword,
      'privileges': AdminPrivilege.keysOf(input.privileges),
    });

    final data = Map<String, dynamic>.from(result.data as Map);

    return CreateSubAdminResult(
      uid: data['uid'] as String? ?? '',
      loginCode: data['loginCode'] as String? ?? '',
      loginEmail: data['loginEmail'] as String? ?? '',
      // What the server stored (it re-validates and orders the keys).
      privileges: AdminPrivilege.parse(data['privileges']),
      temporaryPassword: input.temporaryPassword,
      fullName: input.fullName,
      contactEmail: input.email,
      emailSent: data['emailSent'] == true,
    );
  }

  @override
  Future<ResendCredentialsResult> resendCredentials(String uid) async {
    final result = await _functions
        .httpsCallable('resendSubAdminCredentials')
        .call({'uid': uid});

    final data = Map<String, dynamic>.from(result.data as Map);

    return ResendCredentialsResult(
      emailSent: data['emailSent'] == true,
      temporaryPassword: data['temporaryPassword'] as String?,
    );
  }

  @override
  Future<void> updatePrivileges(
    String uid,
    Set<AdminPrivilege> privileges,
  ) async {
    await _functions.httpsCallable('updateSubAdminPrivileges').call({
      'uid': uid,
      'privileges': AdminPrivilege.keysOf(privileges),
    });
  }

  @override
  Future<bool> removeSubAdmin(String uid) async {
    final result =
        await _functions.httpsCallable('removeSubAdmin').call({'uid': uid});

    final data = Map<String, dynamic>.from(result.data as Map);

    return data['authDeleted'] != false;
  }
}
