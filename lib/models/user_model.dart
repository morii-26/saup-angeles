import '/enum/emergency_type.dart';

class UserModel {
  final String uid;
  final String fullName;
  final String email;
  final String role;
  final String employeeId;
  final EmergencyType department;

  /// Download URL of the dispatcher's avatar in Firebase Storage; null until
  /// they upload one.
  final String? photoURL;

  /// The agency (emergency service) the Super Admin assigned this dispatcher
  /// to. Empty for dispatchers created before agencies existed. New
  /// responders inherit it (server-side, in `createResponder`).
  final String assignedAgencyID;
  final String assignedAgencyName;

  /// Same value as [assignedAgencyID]; the name firestore.rules use.
  String get serviceID => assignedAgencyID;

  const UserModel({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.role,
    required this.employeeId,
    required this.department,
    this.photoURL,
    this.assignedAgencyID = '',
    this.assignedAgencyName = '',
  });

  factory UserModel.fromMap(
    Map<String, dynamic> map,
    String documentId,
  ) {
    return UserModel(
      uid: documentId,
      fullName: map['fullName'] as String,
      email: map['email'] as String,
      role: map['role'] as String,
      employeeId: map['employeeId'] as String,
      department: EmergencyType.values.firstWhere(
        (type) => type.name == map['department'],
      ),
      photoURL: map['photoURL'] as String?,
      // `serviceID` is what firestore.rules read; older docs only have
      // assignedAgencyID until the backfill has run.
      assignedAgencyID: (map['serviceID'] as String?)?.trim().isNotEmpty == true
          ? (map['serviceID'] as String).trim()
          : (map['assignedAgencyID'] as String? ?? ''),
      assignedAgencyName: map['assignedAgencyName'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'fullName': fullName,
      'email': email,
      'role': role,
      'employeeId': employeeId,
      'department': department.name,
      'photoURL': photoURL,
      'serviceID': assignedAgencyID,
      'assignedAgencyID': assignedAgencyID,
      'assignedAgencyName': assignedAgencyName,
    };
  }

  UserModel copyWith({
    String? photoURL,
    String? assignedAgencyID,
    String? assignedAgencyName,
  }) {
    return UserModel(
      uid: uid,
      fullName: fullName,
      email: email,
      role: role,
      employeeId: employeeId,
      department: department,
      photoURL: photoURL ?? this.photoURL,
      assignedAgencyID: assignedAgencyID ?? this.assignedAgencyID,
      assignedAgencyName: assignedAgencyName ?? this.assignedAgencyName,
    );
  }
}
