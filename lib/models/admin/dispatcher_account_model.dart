import 'package:cloud_firestore/cloud_firestore.dart';
import '/utils/epoch_millis.dart';

import '/enum/emergency_type.dart';

/// A dispatcher as the Super Admin sees them (read from `dispatcher`).
class DispatcherAccount {
  final String uid;
  final String fullName;
  final String email;
  final String employeeId;
  final String contactNumber;
  final EmergencyType department;
  final DateTime? createdAt;

  /// The agency (emergency service) this dispatcher was assigned to; empty
  /// for dispatchers created before agencies existed.
  final String assignedAgencyID;
  final String assignedAgencyName;

  const DispatcherAccount({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.employeeId,
    required this.contactNumber,
    required this.department,
    this.createdAt,
    this.assignedAgencyID = '',
    this.assignedAgencyName = '',
  });

  /// Returns null for documents with an unknown department so one bad
  /// document can't break the whole list.
  static DispatcherAccount? tryFromMap(
    Map<String, dynamic> map,
    String documentId,
  ) {
    final matches = EmergencyType.values.where(
      (type) => type.name == map['department'],
    );

    if (matches.isEmpty) return null;

    final createdAt = map['createdAt'];

    return DispatcherAccount(
      uid: documentId,
      fullName: (map['fullName'] as String?) ?? '',
      email: (map['email'] as String?) ?? '',
      employeeId: (map['employeeId'] as String?) ?? '',
      contactNumber: (map['contactNumber'] as String?) ?? '',
      department: matches.first,
      createdAt: parseEpochDateTime(
        createdAt,
        secondsBelow: kEpochSecondsCutoff,
      ),
      assignedAgencyID: (map['serviceID'] as String?)?.trim().isNotEmpty == true
          ? (map['serviceID'] as String).trim()
          : ((map['assignedAgencyID'] as String?) ?? ''),
      assignedAgencyName: (map['assignedAgencyName'] as String?) ?? '',
    );
  }
}

/// What the Super Admin types into the create form.
class NewDispatcherInput {
  final String fullName;
  final String email;
  final String temporaryPassword;
  final String contactNumber;
  final EmergencyType department;

  /// ID of the `emergencyServices` document the dispatcher is assigned to.
  /// The server re-checks that it exists, is active and matches [department]
  /// and stores the agency name itself.
  final String assignedAgencyID;

  const NewDispatcherInput({
    required this.fullName,
    required this.email,
    required this.temporaryPassword,
    required this.contactNumber,
    required this.department,
    required this.assignedAgencyID,
  });
}

/// What `createDispatcher` returns. The server never sends the password back;
/// [temporaryPassword] is the one the Super Admin typed, carried here by the
/// repository so the "copy details" dialog can show it once.
class CreateDispatcherResult {
  final String uid;
  final String employeeId;

  /// False when the account exists but the credentials email failed, so the
  /// Super Admin must hand the details over directly.
  final bool emailSent;

  /// The 8-character code the dispatcher signs in with (MEDI0001, POLI0001 or FIRE0001). Empty for a
  /// linked account, which signs in with its existing email and password.
  final String loginCode;

  /// The person already had a verified citizen account, so that same login was
  /// given dashboard access instead of creating a second one.
  final bool linkedExistingAccount;

  /// The synthetic Firebase Auth address behind [loginCode], e.g.
  /// medi0001@dispatcher.saupangeles.app. Empty for a linked account.
  final String loginEmail;

  /// The first password, as entered in the create form. Not stored anywhere.
  final String temporaryPassword;

  /// Name and contact email as submitted, for the "copy details" dialog.
  final String fullName;
  final String contactEmail;

  const CreateDispatcherResult({
    required this.uid,
    required this.employeeId,
    required this.emailSent,
    this.loginCode = '',
    this.linkedExistingAccount = false,
    this.loginEmail = '',
    this.temporaryPassword = '',
    this.fullName = '',
    this.contactEmail = '',
  });
}
