import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/admin/admin_model.dart';
import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/models/report_model.dart';
import '/models/user_model.dart';
import '/providers/admin/global_report_provider.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/services/pdf/report_pdf_service.dart';
import '/state/report_export_state.dart';

/// Bulk PDF export for the Super Admin's All Reports tab.
///
/// Same rules as the dispatcher's export: only RESOLVED reports can be
/// exported, and the admin must tick reports first. Nothing is exported by
/// default.
class GlobalReportsExportViewModel extends Notifier<ReportExportState> {
  /// One PDF is built in the browser, so keep it to a sensible size.
  static const maxPdfReports = 50;

  /// Only resolved reports are exportable (they are final).
  static bool isSelectable(ReportModel report) =>
      report.status == ReportStatus.resolved;

  /// Reference numbers copied into the audit entry (the count is always exact).
  static const _auditReferenceLimit = 50;

  @override
  ReportExportState build() {
    // A different Super Admin signing in starts with nothing selected.
    ref.watch(authProvider.select((s) => s.admin?.uid));

    return const ReportExportState();
  }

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

  /// Ticks every resolved report matching the current filters.
  void selectAllResolved() {
    setSelected([
      for (final r in ref.read(filteredGlobalReportsProvider))
        if (isSelectable(r)) r.reportID,
    ], true);
  }

  /// What the next export will contain: the ticked reports that are still
  /// resolved, newest first. Ticked ids are looked up in the live stream, so
  /// a report that vanished is simply dropped.
  List<ReportModel> scopeReports() {
    final all = ref.read(globalReportsProvider).value ?? const <ReportModel>[];

    return [
      for (final r in all)
        if (state.selectedIds.contains(r.reportID) && isSelectable(r)) r,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  /// Builds one PDF of the scope and downloads it. Returns how many reports
  /// were exported (0 if an export was already running).
  ///
  /// Throws [StateError] (user-readable message) for no selection or one
  /// over [maxPdfReports]; [ReportPdfException] when the PDF itself fails.
  Future<int> exportPdf() async {
    if (state.isExporting) return 0;

    final reports = scopeReports();

    if (reports.isEmpty) {
      throw StateError('Tick at least one resolved report to export.');
    }

    if (reports.length > maxPdfReports) {
      throw StateError(
        'A PDF can hold up to $maxPdfReports reports, but ${reports.length} '
        'are selected. Untick some to export up to $maxPdfReports at a time.',
      );
    }

    final admin = ref.read(authProvider).admin;
    final names = ref.read(reporterNamesProvider);

    state = state.copyWith(isExporting: true);

    try {
      await ReportPdfService.downloadMany(
        reports: reports,
        reporterNameOf: (report) =>
            _reporterName(report, names[report.userID]),
        exportedBy: _asUser(admin),
      );

      _audit(reports, admin);

      state = state.copyWith(selectedIds: {}, isExporting: false);

      return reports.length;
    } catch (_) {
      state = state.copyWith(isExporting: false);
      rethrow;
    }
  }

  /// Only a successful export is audited. Never throws or blocks the export
  /// (AuditLoggerService.log returns false instead of throwing).
  void _audit(List<ReportModel> reports, AdminModel? admin) {
    unawaited(
      ref.read(auditLoggerProvider).log(
        action: AuditAction.reportExportPdf,
        actorType: AuditActorType.superAdmin,
        actorName: admin?.fullName,
        targetType: AuditTargetType.report,
        metadata: {
          'exportFormat': 'pdf',
          'bulk': true,
          'count': reports.length,
          'referenceNumbers': [
            for (final r in reports.take(_auditReferenceLimit))
              r.referenceNumber,
          ],
          if (reports.length > _auditReferenceLimit)
            'referenceNumbersTruncated': true,
        },
      ),
    );
  }

  /// The PDF footer only needs a name and role, so adapt the admin to a
  /// UserModel (same adapter as the single-report export dialog).
  static UserModel? _asUser(AdminModel? admin) {
    if (admin == null) return null;

    return UserModel(
      uid: admin.uid,
      fullName: admin.fullName,
      email: admin.email,
      role: admin.role,
      employeeId: '',
      department: EmergencyType.medical,
    );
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
