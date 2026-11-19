import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/fire_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/report_priority.dart';
import '/enum/report_status.dart';
import '/enum/report_type.dart';
import '/models/audit/audit_action.dart';
import '/models/audit/audit_constants.dart';
import '/models/report_model.dart';
import '/providers/audit_provider.dart';
import '/providers/auth_provider.dart';
import '/providers/station_location_provider.dart';
import '/services/clock/app_clock.dart';
import '/state/walk_in_report_state.dart';
import '/utils/audit/report_audit_metadata.dart';
import '/utils/sms_report_helpers.dart' show generateReferenceNumber;
import '/utils/walk_in_report_helpers.dart';
import '/viewmodels/reports_viewmodel.dart' show reportRepositoryProvider;

/// What a successful submit tells the dialog.
@immutable
class WalkInSubmission {
  const WalkInSubmission({
    required this.referenceNumber,
    required this.reportId,
    required this.alerted,
    required this.reachedQueue,
  });

  final String referenceNumber;
  final String reportId;

  /// The extra services the report also alerts.
  final List<EmergencyType> alerted;

  /// Whether the station's own response document appeared: true = yes,
  /// false = the report is saved but the station queue did not pick it up in
  /// time, null = could not be checked.
  final bool? reachedQueue;
}

/// Backs the "Log Walk-in Report" form.
///
/// The incident type and station are never chosen on the form: the report
/// takes the signed-in dispatcher's own department and station, so it always
/// lands in their Live Incidents list. Only the shared incident
/// (`reports/{reportID}`) is written here; the per-service
/// `responses/{reportID}_{serviceType}` documents are created by the
/// onReportCreated Cloud Function, as for SMS reports.
class WalkInReportViewModel extends Notifier<WalkInReportState> {
  @override
  WalkInReportState build() {
    // A draft belongs to the dispatcher who started it.
    ref.watch(currentDispatcherProvider.select((d) => d?.uid));

    final department =
        ref.read(currentDispatcherProvider)?.department ?? EmergencyType.medical;

    return WalkInReportState(
      referenceNumber: generateReferenceNumber(),
      emergencyType: department,
    );
  }

  // ─── Fields ──────────────────────────────────────────────────────────────

  void setReporterDeclined(bool value) =>
      state = state.copyWith(reporterDeclined: value);

  void setReporterName(String value) =>
      state = state.copyWith(reporterName: value);

  void setContactNumber(String value) =>
      state = state.copyWith(contactNumber: value);

  void setDescription(String value) =>
      state = state.copyWith(description: value);

  void setLandmark(String value) => state = state.copyWith(landmark: value);

  void setLatitudeText(String value) =>
      state = state.copyWith(latitudeText: value);

  void setLongitudeText(String value) =>
      state = state.copyWith(longitudeText: value);

  void setCoordinates(String latitude, String longitude) => state =
      state.copyWith(latitudeText: latitude, longitudeText: longitude);

  /// Police only. Switching back to Emergency forgets the concern type, and a
  /// non-emergency alerts nobody else.
  void setNonEmergency(bool value) {
    if (!state.isPolice) return;

    state = state.copyWith(
      nonEmergency: value,
      policeConcern: value ? state.policeConcern : null,
      alsoAlert: value ? const {} : state.alsoAlert,
    );
  }

  void setPoliceConcern(PoliceConcernTypeEnum? value) =>
      state = state.copyWith(policeConcern: value);

  void setFireType(FireTypeEnum? value) =>
      state = state.copyWith(fireType: value);

  void setPriority(ReportPriorityEnum? value) =>
      state = state.copyWith(priorityOverride: value);

  void toggleAlso(EmergencyType service) {
    if (service == state.emergencyType || state.isPoliceNonEmergency) return;

    final next = {...state.alsoAlert};

    if (!next.remove(service)) next.add(service);

    state = state.copyWith(alsoAlert: next);
  }

  /// Fills the pin with the dispatcher's own station (for something happening
  /// at or right outside the station). Returns false when the station has no
  /// location on file.
  bool useStationLocation() {
    final station = ref.read(stationLocationProvider);
    final position = station.position;

    if (!station.isReady || position == null) return false;

    setCoordinates(
      position.latitude.toStringAsFixed(7),
      position.longitude.toStringAsFixed(7),
    );

    return true;
  }

  // ─── Submit ──────────────────────────────────────────────────────────────

  /// Builds the report from the form and writes it to `reports`, then checks
  /// that the station's response appeared. On failure it records
  /// [WalkInReportState.errorMessage] and rethrows, like the other ViewModel
  /// writes.
  Future<WalkInSubmission> submit() async {
    final repository = ref.read(reportRepositoryProvider);
    final audit = ref.read(auditLoggerProvider);
    final dispatcher = ref.read(currentDispatcherProvider);

    if (repository == null) {
      const message = 'No repository available.';
      state = state.copyWith(errorMessage: message);
      throw StateError(message);
    }

    state = state.copyWith(isSubmitting: true, errorMessage: null);

    try {
      final form = state;

      if (!form.isValid) {
        throw StateError('Fill in: ${form.missing.join(', ')}.');
      }

      final point = form.location!;

      // Department and station come from the signed-in dispatcher, never from
      // the form.
      final type = dispatcher?.department ?? form.emergencyType;
      final nonEmergency = type == EmergencyType.police && form.nonEmergency;
      final alerted = nonEmergency
          ? const <EmergencyType>[]
          : [
              for (final s in walkInAlertOptions(type))
                if (form.alsoAlert.contains(s)) s,
            ];

      // Collisions are rare, but a duplicate reference number on an emergency
      // report is worth one cheap read to rule out.
      var reference = form.referenceNumber;

      try {
        for (var attempt = 0;
            attempt < 3 && await repository.referenceNumberExists(reference);
            attempt++) {
          reference = generateReferenceNumber();
        }
      } catch (e) {
        // Best effort: never lose a report over this read.
        debugPrint('[WALK-IN] Reference number check skipped: $e');
      }

      final report = ReportModel(
        additionalInformation: '',
        // The dispatcher's own station: kept for the primary response.
        serviceID: dispatcher?.assignedAgencyID ?? '',
        attachments: const [],
        createdAt: AppClock.realNow(), // replaced by serverTimestamp in the repo
        description: form.description.trim(),
        location: point,
        referenceNumber: reference,
        reportID: '', // replaced by the generated document ID in the repo
        status: ReportStatus.pending,
        emergencyType: type,
        reportType: ReportType.walkIn,
        userID: '',
        victims: const [],
        guidanceAnswers: const [],
        priority: form.priority,
        // A police report is non-emergency exactly when it carries a concern
        // type; a fire report records its fire type. Null for everything else.
        policeConcernType: nonEmergency ? form.policeConcern : null,
        fireType: type == EmergencyType.fire ? form.fireType : null,
        secondaryServices: alerted,
        contactNumber: form.contactNumber.trim(),
        reporterName: walkInReporterName(
          form.reporterName,
          declined: form.reporterDeclined,
        ),
        landmark: form.landmark.trim(),
      );

      final reportId = await repository.createReport(report);

      unawaited(
        audit.log(
          action: AuditAction.reportCreateWalkIn,
          actorType: AuditActorType.dispatcher,
          actorName: dispatcher?.fullName,
          targetId: reportId,
          targetType: AuditTargetType.report,
          metadata: reportAuditMetadata(report),
        ),
      );

      // The report is saved. Now make sure the station's response appeared:
      // the queue is built from `responses`, which only the Cloud Function
      // writes, so a report that never gets one would never show up.
      final reached = await repository.waitForResponse(reportId, type);

      state = state.copyWith(isSubmitting: false);

      return WalkInSubmission(
        referenceNumber: reference,
        reportId: reportId,
        alerted: alerted,
        reachedQueue: reached,
      );
    } catch (e, stackTrace) {
      debugPrint('[WALK-IN] submit failed: $e');
      debugPrint('$stackTrace');

      state = state.copyWith(
        isSubmitting: false,
        errorMessage: 'Failed to create the report: $e',
      );
      rethrow;
    }
  }
}
