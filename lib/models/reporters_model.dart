class ReportersModel {
  final String userID;
  final String firstName;
  final String middleName;
  final String lastName;

  const ReportersModel({
    required this.userID,
    required this.firstName,
    required this.middleName,
    required this.lastName,
  });

  factory ReportersModel.fromMap(Map<String, dynamic> map) {
    return ReportersModel(
      userID: map['userID'] as String? ?? '',
      firstName: map['firstName'] as String? ?? '',
      middleName: map['middleName'] as String? ?? '',
      lastName: map['lastName'] as String? ?? '',
    );
  }

  String get fullName {
    return [
      firstName,
      middleName,
      lastName,
    ].where((name) => name.trim().isNotEmpty).join(' ');
  }
}