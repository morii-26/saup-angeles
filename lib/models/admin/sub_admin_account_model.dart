import '/models/admin/admin_model.dart';
import '/models/admin/admin_privilege.dart';
import '/utils/epoch_millis.dart';

/// A Super Admin sub-role account as the primary Super Admin sees it (read
/// from `superAdmins` where `role == "superAdminSub"`).
class SubAdminAccount {
  final String uid;
  final String fullName;
  final String email;
  final String contactNumber;

  /// The SADM#### code they sign in with.
  final String loginCode;

  /// The synthetic Firebase Auth address behind [loginCode].
  final String loginEmail;
  final Set<AdminPrivilege> privileges;

  /// True until they replace the temporary password at their first sign-in.
  final bool mustChangePassword;
  final DateTime? createdAt;

  const SubAdminAccount({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.contactNumber,
    required this.loginCode,
    required this.privileges,
    this.loginEmail = '',
    this.mustChangePassword = false,
    this.createdAt,
  });

  /// Null for a document that is not a sub-role account, so one stray
  /// document cannot break the list.
  static SubAdminAccount? tryFromMap(
    Map<String, dynamic> map,
    String documentId,
  ) {
    if (map['role'] != kSuperAdminSubRole) return null;

    return SubAdminAccount(
      uid: documentId,
      fullName: (map['fullName'] as String?) ?? '',
      email: (map['email'] as String?) ?? '',
      contactNumber: (map['contactNumber'] as String?) ?? '',
      loginCode: (map['loginCode'] as String?) ?? '',
      loginEmail: (map['loginEmail'] as String?) ?? '',
      privileges: AdminPrivilege.parse(map['privileges']),
      mustChangePassword: map['mustChangePassword'] == true,
      createdAt: parseEpochDateTime(
        map['createdAt'],
        secondsBelow: kEpochSecondsCutoff,
      ),
    );
  }
}

/// What the primary Super Admin types into the create form.
class NewSubAdminInput {
  final String fullName;
  final String email;
  final String contactNumber;
  final String temporaryPassword;
  final Set<AdminPrivilege> privileges;

  const NewSubAdminInput({
    required this.fullName,
    required this.email,
    required this.contactNumber,
    required this.temporaryPassword,
    required this.privileges,
  });
}

/// What `createSubAdmin` returns. The server never sends the password back;
/// [temporaryPassword] is the one typed in the form, carried here by the
/// repository so the credentials dialog can show it once.
class CreateSubAdminResult {
  final String uid;

  /// The SADM#### code they sign in with.
  final String loginCode;

  /// The synthetic Firebase Auth address behind [loginCode].
  final String loginEmail;
  final Set<AdminPrivilege> privileges;
  final String temporaryPassword;

  /// Name and contact email as submitted.
  final String fullName;
  final String contactEmail;

  /// Whether the sign-in email was accepted by the mail server. When false
  /// the primary Super Admin must hand the details over.
  final bool emailSent;

  const CreateSubAdminResult({
    required this.uid,
    required this.loginCode,
    required this.loginEmail,
    required this.privileges,
    required this.temporaryPassword,
    required this.fullName,
    required this.contactEmail,
    this.emailSent = false,
  });
}

/// What `resendSubAdminCredentials` returns.
class ResendCredentialsResult {
  /// Whether the new sign-in email was accepted by the mail server.
  final bool emailSent;

  /// The NEW password, present only when it could not be emailed (then
  /// nobody else has it and it must be handed over).
  final String? temporaryPassword;

  const ResendCredentialsResult({
    required this.emailSent,
    this.temporaryPassword,
  });
}
