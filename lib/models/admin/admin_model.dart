/// A Super Admin, read from `superAdmins/{uid}`. Super Admins have no
/// department and are not stored in the `dispatcher` collection.
///
/// The document must carry `role: "superAdmin"`; a document without it does
/// not grant access (see [kSuperAdminRole]).
const String kSuperAdminRole = 'superAdmin';

class AdminModel {
  final String uid;
  final String fullName;
  final String email;
  final String role;

  const AdminModel({
    required this.uid,
    required this.fullName,
    required this.email,
    this.role = kSuperAdminRole,
  });

  factory AdminModel.fromMap(Map<String, dynamic> map, String documentId) {
    return AdminModel(
      uid: documentId,
      fullName: (map['fullName'] as String?) ?? 'Super Admin',
      email: (map['email'] as String?) ?? '',
      role: (map['role'] as String?) ?? '',
    );
  }
}
