import '/models/admin/admin_privilege.dart';
import '/models/admin/sub_admin_account_model.dart';

/// Super Admin sub-role accounts. Only the primary Super Admin can use it:
/// the Cloud Functions behind it refuse anyone else.
abstract class SubAdminRepository {
  /// Live list of every sub-role account.
  Stream<List<SubAdminAccount>> watchSubAdmins();

  /// Calls the `createSubAdmin` Cloud Function. Throws
  /// FirebaseFunctionsException unchanged so the ViewModel can read `.code`.
  Future<CreateSubAdminResult> createSubAdmin(NewSubAdminInput input);

  /// Calls `updateSubAdminPrivileges`: replaces the account's privileges.
  Future<void> updatePrivileges(String uid, Set<AdminPrivilege> privileges);

  /// Calls `resendSubAdminCredentials`: a new first password, emailed again.
  /// Only works until the person has signed in for the first time.
  Future<ResendCredentialsResult> resendCredentials(String uid);

  /// Calls `removeSubAdmin`. Resolves with whether the login itself was also
  /// deleted (false = it was only disabled and should be tidied in Firebase
  /// Authentication).
  Future<bool> removeSubAdmin(String uid);
}
