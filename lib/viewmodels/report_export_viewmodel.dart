import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_status.dart';
import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/models/report_model.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/services/pdf/report_pdf_service.dart';
import '/state/report_export_state.dart';
import '/viewmodels/reports_viewmodel.dart';

/// Multi-select + bulk PDF export for RESOLVED reports (Reports tab).
class ReportExportViewModel extends Notifier<ReportExportState> {
  /// One PDF is built in the browser, so keep it to a sensible size.
  static const maxPerExport = 50;

  @override
  ReportExportState build() {
    // A different dispatcher signing in starts with nothing selected.
    ref.watch(currentDispatcherProvider.select((d) => d?.uid));

    return const ReportExportState();
  }

  /// Only resolved reports can be exported in bulk.
  static bool isSelectable(ReportModel report) =>
      report.status == ReportStatus.resolved;

  void setSelected(Iterable<String> ids, bool selected) {
    final next = {...state.selectedIds};

    if (selected) {
      next.addAll(ids);
    } else {
      next.removeAll(ids);
    }

    state = state.copyWith(selectedIds: next);
  }

  void clear() => state = state.copyWith(selectedIds: {});

  /// Builds one PDF from every selected report and downloads it. Returns how
  /// many reports were exported and clears the selection.
  ///
  /// Throws [StateError] (with a user-readable message) when nothing valid is
  /// selected or the selection is over [maxPerExport]; throws
  /// [ReportPdfException] when the PDF itself fails.
  Future<int> exportSelected() async {
    if (state.isExporting) return 0;

    final reportState = ref.read(reportProvider);
    final dispatcher = ref.read(currentDispatcherProvider);
    final audit = ref.read(auditLoggerProvider);

    // Resolve ids against the live stream, so a report that vanished (or was
    // never resolved) is dropped instead of exported.
    final reports = [
      for (final report in reportState.reports)
        if (state.selectedIds.contains(report.reportID) &&
            isSelectable(report))
          report,
    ]..sort((a, b) => (b.resolvedAt ?? b.createdAt)
        .compareTo(a.resolvedAt ?? a.createdAt));

    if (reports.isEmpty) {
      throw StateError('Select at least one resolved report to export.');
    }

    if (reports.length > maxPerExport) {
      throw StateError(
        'You can export up to $maxPerExport reports at a time. '
        'Deselect ${reports.length - maxPerExport} and try again.',
      );
    }

    state = state.copyWith(isExporting: true);

    try {
      await ReportPdfService.downloadMany(
        reports: reports,
        reporterNameOf: (report) => _reporterName(
          report,
          reportState.reporters[report.userID]?.fullName,
        ),
        exportedBy: dispatcher,
      );

      // Only a successful export is audited.
      unawaited(
        audit.log(
          action: AuditAction.reportExportPdf,
          actorType: AuditActorType.dispatcher,
          actorName: dispatcher?.fullName,
          targetType: AuditTargetType.report,
          metadata: {
            'exportFormat': 'pdf',
            'bulk': true,
            'count': reports.length,
            'referenceNumbers': [for (final r in reports) r.referenceNumber],
          },
        ),
      );

      state = state.copyWith(selectedIds: {}, isExporting: false);

      return reports.length;
    } catch (_) {
      state = state.copyWith(isExporting: false);
      rethrow;
    }
  }

  /// Same fallback chain as the report detail dialog.
  static String _reporterName(ReportModel report, String? storedName) {
    final locked = report.lockedReporterName;
    if (locked != null) return locked;
    if (storedName != null && storedName.trim().isNotEmpty) return storedName;
    if (report.reporterName.trim().isNotEmpty) return report.reporterName;
    if (report.contactNumber.isNotEmpty) {
      return 'Guest (${report.contactNumber})';
    }
    return 'Unknown reporter';
  }
}
