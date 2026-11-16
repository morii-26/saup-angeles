import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

import '/models/admin/delete_dispatcher_result.dart';
import '/models/admin/dispatcher_account_model.dart';
import '/repositories/admin/dispatcher_admin_repository.dart';

class FirestoreDispatcherAdminRepository implements DispatcherAdminRepository {
  final FirebaseFirestore _firestore;
  final FirebaseFunctions _functions;

  FirestoreDispatcherAdminRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functions = functions ?? FirebaseFunctions.instance;

  @override
  Stream<List<DispatcherAccount>> watchDispatchers() {
    return _firestore.collection('dispatcher').snapshots().map((snapshot) {
      final accounts = snapshot.docs
          .map((doc) => DispatcherAccount.tryFromMap(doc.data(), doc.id))
          .whereType<DispatcherAccount>()
          .toList();

      // Sort client-side: no composite index needed, and the list is small.
      accounts.sort((a, b) {
        final byDepartment = a.department.index.compareTo(b.department.index);
        if (byDepartment != 0) return byDepartment;
        return a.employeeId.compareTo(b.employeeId);
      });

      return accounts;
    });
  }

  @override
  Future<CreateDispatcherResult> createDispatcher(
    NewDispatcherInput input,
  ) async {
    final result = await _functions.httpsCallable('createDispatcher').call({
      'fullName': input.fullName,
      'email': input.email,
      'temporaryPassword': input.temporaryPassword,
      'contactNumber': input.contactNumber,
      'department': input.department.name,
      'serviceID': input.assignedAgencyID,
      'assignedAgencyID': input.assignedAgencyID,
    });

    final data = Map<String, dynamic>.from(result.data as Map);

    return CreateDispatcherResult(
      uid: data['uid'] as String? ?? '',
      employeeId: data['employeeId'] as String? ?? '',
      emailSent: data['emailSent'] == true,
      loginCode: data['loginCode'] as String? ?? '',
      linkedExistingAccount: data['linkedExistingAccount'] == true,
      loginEmail: data['loginEmail'] as String? ?? '',
      temporaryPassword: input.temporaryPassword,
      fullName: input.fullName,
      contactEmail: input.email,
    );
  }

  @override
  Future<DeleteDispatcherResult> deleteDispatcher(String uid) async {
    // FirebaseFunctionsException is deliberately not wrapped: the ViewModel
    // reads `.code` (failed-precondition = last dispatcher in the agency).
    final result = await _functions
        .httpsCallable('deleteDispatcher')
        .call({'uid': uid});

    final data = Map<String, dynamic>.from(result.data as Map);

    return DeleteDispatcherResult(
      authAccountRemoved: data['authDeleted'] != false,
      loginKept: data['loginKept'] == true,
    );
  }
}