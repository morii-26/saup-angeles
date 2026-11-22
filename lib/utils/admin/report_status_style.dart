import 'package:flutter/material.dart';

import '/enum/report_status.dart';
import '/utils/app_colors.dart';

String statusLabel(ReportStatus status) {
  switch (status) {
    case ReportStatus.pending:
      return 'Pending';
    case ReportStatus.accepted:
      return 'Accepted';
    case ReportStatus.dispatched:
      return 'Dispatched';
    case ReportStatus.onScene:
      return 'On Scene';
    case ReportStatus.held:
      return 'On Hold';
    case ReportStatus.resolved:
      return 'Resolved';
    case ReportStatus.cancelled:
      return 'Cancelled';
  }
}

Color statusColor(ReportStatus status) {
  switch (status) {
    // One distinct, restrained hue per stage: amber waits, blues are
    // moving, teal is on site, green is done.
    case ReportStatus.pending:
      return AppColors.warning;
    case ReportStatus.accepted:
      return AppColors.active;
    case ReportStatus.dispatched:
      return const Color(0xFF4F46E5);
    case ReportStatus.onScene:
      return const Color(0xFF0F766E);
    case ReportStatus.held:
      return const Color(0xFF64748B);
    case ReportStatus.resolved:
      return AppColors.success;
    case ReportStatus.cancelled:
      return AppColors.error;
  }
}
