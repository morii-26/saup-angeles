import 'package:flutter/material.dart';

import '/enum/emergency_type.dart';

/// Colour of the Dispatcher Dashboard's sidebar and top bar, by the
/// dispatcher's department: a deep, dark shade of the department's colour
/// (Fire crimson, Medical forest green, Police navy). Light text and icons
/// stay readable on all three (AppColors.onChrome / onChromeMuted).
///
/// The page behind the content stays AppColors.dashboardBackground (#DCD7C9).
extension DepartmentChrome on EmergencyType {
  Color get chromeColor => switch (this) {
        EmergencyType.fire => const Color(0xFF5C1A1B),
        EmergencyType.medical => const Color(0xFF1B4332),
        EmergencyType.police => const Color(0xFF1B2A4A),
      };
}
