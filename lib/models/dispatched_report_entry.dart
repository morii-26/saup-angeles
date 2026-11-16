import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import 'response_model.dart';

/// One row of a responder's "Dispatched Reports" history.
///
/// Built from the station's `responses/{reportID}_{serviceType}` document
/// (who was assigned, when, and how it ended) plus the few display fields of
/// the matching `reports/{reportID}` document. Read-only: there is no toMap().
class DispatchedReportEntry {
  final String reportID;
  final String responseID;
  final String referenceNumber;
  final EmergencyType serviceType;
  final ReportStatus status;
  final String description;
  final String locationDescription;

  /// True when the responder was on this incident as the paired partner
  /// officer (police buddy system) rather than as the primary responder.
  final bool wasPartner;

  /// When the dispatcher assigned the responder (`acceptedAt`). Older
  /// responses fall back to `dispatchedAt`, then to when the response was
  /// created, so every entry has a date to sort and filter by.
  final DateTime? assignedAt;
  final DateTime? dispatchedAt;
  final DateTime? arrivedAt;
  final DateTime? resolvedAt;

  const DispatchedReportEntry({
    required this.reportID,
    required this.responseID,
    required this.serviceType,
    required this.status,
    this.referenceNumber = '',
    this.description = '',
    this.locationDescription = '',
    this.wasPartner = false,
    this.assignedAt,
    this.dispatchedAt,
    this.arrivedAt,
    this.resolvedAt,
  });

  /// The date the history is sorted and date-filtered by.
  DateTime? get occurredAt => assignedAt;

  /// [report] is the raw `reports` document (or null when it could not be
  /// read; the entry then still shows, just without the report's text).
  factory DispatchedReportEntry.fromResponse(
    ResponseModel response, {
    Map<String, dynamic>? report,
    bool wasPartner = false,
  }) {
    String text(String key) => (report?[key] as String?)?.trim() ?? '';

    return DispatchedReportEntry(
      reportID: response.reportID,
      responseID: response.responseID,
      serviceType: response.serviceType,
      status: response.status,
      referenceNumber: text('referenceNumber'),
      description: text('description'),
      locationDescription: text('locationDescription'),
      wasPartner: wasPartner,
      assignedAt: response.acceptedAt ?? response.dispatchedAt ?? response.createdAt,
      dispatchedAt: response.dispatchedAt,
      arrivedAt: response.arrivedAt,
      resolvedAt: response.resolvedAt ??
          // Tolerate a report-level resolvedAt on documents that predate it.
          (report?['resolvedAt'] as Timestamp?)?.toDate(),
    );
  }
}
