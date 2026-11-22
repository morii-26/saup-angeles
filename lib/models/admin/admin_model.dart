import '/models/admin/admin_privilege.dart';

/// A Super Admin account, read from `superAdmins/{uid}`. Super Admins have no
/// department and are not stored in the `dispatcher` collection.
///
/// Two kinds of document live there, told apart by `role`:
///  * [kSuperAdminRole]: the primary Super Admin. Holds every privilege and
///    alone manages sub-role accounts.
///  * [kSuperAdminSubRole]: a sub-role account, created by the primary. It
///    holds only the privileges listed in `privileges` (see
///    [AdminPrivilege]), plus Dashboard and Profile, which every account has.
///
/// A document with any other role (or none) does not grant access.
const String kSuperAdminRole = 'superAdmin';
const String kSuperAdminSubRole = 'superAdminSub';

class AdminModel {
  final String uid;
  final String fullName;
  final String email;
  final String role;

  /// What a sub-role account may do. Ignored for the primary Super Admin:
  /// use [can], which already knows the primary may do everything.
  final Set<AdminPrivilege> privileges;

  const AdminModel({
    required this.uid,
    required this.fullName,
    required this.email,
    this.role = kSuperAdminRole,
    this.privileges = const {},
  });

  factory AdminModel.fromMap(Map<String, dynamic> map, String documentId) {
    return AdminModel(
      uid: documentId,
      fullName: (map['fullName'] as String?) ?? 'Super Admin',
      email: (map['email'] as String?) ?? '',
      role: (map['role'] as String?) ?? '',
      privileges: AdminPrivilege.parse(map['privileges']),
    );
  }

  /// The primary Super Admin.
  bool get isPrimary => role == kSuperAdminRole;

  /// A sub-role account.
  bool get isSubRole => role == kSuperAdminSubRole;

  /// Whether this account may use [privilege]. Always true for the primary.
  bool can(AdminPrivilege privilege) =>
      isPrimary || (isSubRole && privileges.contains(privilege));
}
