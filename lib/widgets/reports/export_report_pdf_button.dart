import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/models/report_model.dart';
import '/models/user_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/services/pdf/report_pdf_service.dart';
import '/widgets/common/dialog_kit.dart';

/// "Download PDF Report" button shared by the dispatcher's ReportDetailDialog
/// and the Super Admin's dialogs.
///
/// Visibility rule: it renders nothing unless [ReportModel.canExportPdf]
/// (status == resolved). Callers should still gate their own footer layout on
/// the same getter; this check is the last line of defence, so a pending,
/// accepted, dispatched or onScene report can never be exported from here.
///
/// The button gathers what the PDF needs (station names, a reverse-geocoded
/// address, who is exporting), hands it to [ReportPdfService], which downloads
/// and embeds the reporter and responder photos, and audits a successful
/// export. It keeps its own busy flag so it can't be double-clicked while
/// photos are downloading.
class ExportReportPdfButton extends ConsumerStatefulWidget {
  final ReportModel report;
  final String reporterName;

  const ExportReportPdfButton({
    super.key,
    required this.report,
    required this.reporterName,
  });

  @override
  ConsumerState<ExportReportPdfButton> createState() =>
      _ExportReportPdfButtonState();
}

class _ExportReportPdfButtonState extends ConsumerState<ExportReportPdfButton> {
  bool _busy = false;

  Future<void> _export() async {
    // Grab everything that needs `context`/`ref` before the first await.
    final messenger = ScaffoldMessenger.of(context);
    final dispatcher = ref.read(currentDispatcherProvider);
    final admin = ref.read(authProvider).admin;
    final audit = ref.read(auditLoggerProvider);
    final geocoder = ref.read(geocodingServiceProvider);
    final stations = ref.read(emergencyServicesProvider).value;
    final report = widget.report;

    final stationNames = {
      if (stations != null) for (final s in stations) s.id: s.name,
    };

    // Exported by a Super Admin: the PDF footer only needs name and role
    // (department is unused there), so adapt the admin to a UserModel.
    final exportedBy = dispatcher ??
        (admin == null
            ? null
            : UserModel(
                uid: admin.uid,
                fullName: admin.fullName,
                email: admin.email,
                role: admin.role,
                employeeId: '',
                department: EmergencyType.medical,
              ));

    setState(() => _busy = true);

    try {
      // Reverse geocoding is a nicety: it must never block or fail the export.
      String? address;
      final hasLocation =
          report.location.latitude != 0 || report.location.longitude != 0;

      if (hasLocation) {
        try {
          address = await geocoder
              .reverse(report.location.latitude, report.location.longitude)
              .timeout(const Duration(seconds: 6));
        } catch (e) {
          debugPrint('PDF address lookup skipped: $e');
        }
      }

      await ReportPdfService.download(
        report: report,
        reporterName: widget.reporterName,
        exportedBy: exportedBy,
        stationNames: stationNames,
        address: address,
      );

      // Only a successful export is audited.
      unawaited(
        audit.log(
          action: AuditAction.reportExportPdf,
          actorType: dispatcher != null
              ? AuditActorType.dispatcher
              : AuditActorType.superAdmin,
          actorName: dispatcher?.fullName ?? admin?.fullName,
          targetId: report.reportID,
          targetType: AuditTargetType.report,
          metadata: {
            'referenceNumber': report.referenceNumber,
            'exportFormat': 'pdf',
            'incidentType': report.emergencyType.name,
          },
        ),
      );

      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('PDF report downloaded. Check your Downloads folder.'),
            backgroundColor: Colors.green,
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 3),
          ),
        );
    } on ReportPdfException catch (e, st) {
      debugPrint('PDF export failed at "${e.stage.name}": ${e.cause}\n'
          '${e.stackTrace ?? st}');
      _showExportError(messenger, e.userMessage);
    } catch (e, st) {
      debugPrint('PDF export failed (unexpected): $e\n$st');
      _showExportError(
        messenger,
        'Could not create the PDF report. Please try again. ($e)',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showExportError(ScaffoldMessengerState messenger, String message) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 7),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    // Unresolved reports are never exportable, whoever builds this button.
    if (!widget.report.canExportPdf) return const SizedBox.shrink();

    return DialogButton.secondary(
      label: 'Download PDF Report',
      busyLabel: 'Preparing PDF (loading photos)…',
      icon: Icons.picture_as_pdf_outlined,
      busy: _busy,
      onPressed: _export,
    );
  }
}
