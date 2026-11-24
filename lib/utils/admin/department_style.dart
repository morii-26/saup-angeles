import 'package:flutter/material.dart';

import '/enum/emergency_type.dart';

/// Label, colour and icon per department. Shared by every Super Admin screen
/// (and later the global map pins) so a department looks the same everywhere.
///
/// [label] is DISPLAY text only. The stored key stays `medical` (enum name,
/// `emergencyServices.type`, `responses/{reportID}_medical`), so renaming the
/// label never touches Firestore data. Never write [label] to Firestore.
extension DepartmentStyle on EmergencyType {
  String get label => switch (this) {
        EmergencyType.medical => 'Medical & Rescue',
        EmergencyType.police => 'Police',
        EmergencyType.fire => 'Fire',
      };

  Color get color => switch (this) {
        EmergencyType.medical => const Color(0xFF2E7D32),
        EmergencyType.police => const Color(0xFF1565C0),
        EmergencyType.fire => const Color(0xFFC62828),
      };

  IconData get icon => switch (this) {
        EmergencyType.medical => Icons.medical_services_outlined,
        EmergencyType.police => Icons.local_police_outlined,
        EmergencyType.fire => Icons.local_fire_department_outlined,
      };
}
