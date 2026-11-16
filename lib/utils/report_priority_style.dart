import 'package:flutter/material.dart';

import '/enum/report_priority.dart';
import '/utils/app_colors.dart';

String priorityLabel(ReportPriorityEnum priority) {
  switch (priority) {
    case ReportPriorityEnum.low:
      return 'Low';
    case ReportPriorityEnum.medium:
      return 'Medium';
    case ReportPriorityEnum.high:
      return 'High';
    case ReportPriorityEnum.critical:
      return 'Critical';
  }
}

/// Foreground color (text/icon) for a priority.
Color priorityColor(ReportPriorityEnum priority) {
  switch (priority) {
    case ReportPriorityEnum.low:
      return AppColors.priorityLow;
    case ReportPriorityEnum.medium:
      return AppColors.priorityMedium;
    case ReportPriorityEnum.high:
      return AppColors.priorityHigh;
    case ReportPriorityEnum.critical:
      return AppColors.priorityCritical;
  }
}

/// Tinted background for a priority chip/badge — uses AppColors' existing
/// *Bg tokens rather than computing an alpha blend, so priority chips match
/// the same tint style already used elsewhere in the app.
Color priorityBackgroundColor(ReportPriorityEnum priority) {
  switch (priority) {
    case ReportPriorityEnum.low:
      return AppColors.priorityLowBg;
    case ReportPriorityEnum.medium:
      return AppColors.priorityMediumBg;
    case ReportPriorityEnum.high:
      return AppColors.priorityHighBg;
    case ReportPriorityEnum.critical:
      return AppColors.priorityCriticalBg;
  }
}