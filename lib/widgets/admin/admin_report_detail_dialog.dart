import 'package:flutter/material.dart';

import '/providers/admin/global_report_provider.dart';
import '/widgets/reports/report_detail_dialog.dart';

/// The Super Admin's Report Details dialog.
///
/// It is the SAME dialog the dispatcher gets ([ReportDetailDialog]): same
/// size, same two-column layout, same reporter verification badge, same
/// instruction / notes / status sections. Only the capabilities differ:
/// it reads the all-departments report stream and the `users` names, and it
/// offers no dispatch or priority editing. (Before, this file held a separate,
/// older layout; keeping one dialog means the two dashboards can't drift
/// apart again.)
///
/// Every Super Admin entry point (Reports table, Global Map pin card) calls
/// this one function, so they open an identical dialog.
Future<void> showAdminReportDetailDialog(
  BuildContext context,
  String reportId, {
  VoidCallback? onShowOnMap,
}) {
  return showReportDetailDialog(
    context,
    reportId,
    allowDispatch: false,
    allowPriorityEdit: false,
    allowExportPdf: true,
    allowDispatcherNotes: false,
    reportSource: (ref) => ref.watch(globalReportByIdProvider(reportId)),
    reporterNames: (ref) => ref.watch(reporterNamesProvider),
    onShowOnMap: onShowOnMap,
  );
}
