import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/report_model.dart';
import '/utils/prank_cases.dart';
import '/viewmodels/reports_viewmodel.dart';

/// Every report the station stream delivered: the visible ones and the ones
/// held out of the tables because their sender is suspended or banned.
///
/// The Pranks tab needs both, since a flagged report very often belongs to a
/// restricted sender and would otherwise never show up there.
final allStationReportsProvider = Provider<List<ReportModel>>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));
  final held = ref.watch(reportProvider.select((s) => s.heldReports));

  return [...reports, ...held];
});

/// Flagged reports and their senders' other pending reports (Pranks tab).
final prankCasesProvider = Provider<PrankCases>((ref) {
  return buildPrankCases(ref.watch(allStationReportsProvider));
});

/// Number of prank-flagged reports; the badge on the Pranks sidebar entry.
final prankFlaggedCountProvider = Provider<int>((ref) {
  return ref.watch(prankCasesProvider.select((c) => c.flagged.length));
});

/// One report by ID from [allStationReportsProvider], so the detail dialog can
/// open a held report (the default lookup only sees the visible ones).
ReportModel? stationReportById(WidgetRef ref, String reportID) {
  final all = ref.watch(allStationReportsProvider);

  for (final r in all) {
    if (r.reportID == reportID) return r;
  }

  return null;
}
