import '/enum/emergency_type.dart';
import '/enum/report_type.dart';
import '/models/report_model.dart';

/// What kind of thing happened to a report, from the dispatcher's point of
/// view. Drives both the overlay banner and the header notification bell.
enum NotificationEventType { newReport, dispatched, onScene, resolved }

/// A lightweight, display-only projection of a [ReportModel] event, used by
/// the overlay banner and the header bell. It intentionally does not
/// carry the full report payload — open the report itself (via [reportId])
/// for that.
///
/// Persisted in Firestore at `dispatcher/{dispatcherId}/notifications/{id}`.
class NotificationAlertModel {
  final String id;
  final String reportId;
  final NotificationEventType type;
  final EmergencyType emergencyType;
  final ReportType reportType;
  final String referenceNumber;
  final String description;
  final String assignedResponderName;
  final DateTime occurredAt;
  final bool isRead;

  const NotificationAlertModel({
    required this.id,
    required this.reportId,
    required this.type,
    required this.emergencyType,
    required this.reportType,
    required this.referenceNumber,
    required this.description,
    this.assignedResponderName = '',
    required this.occurredAt,
    this.isRead = false,
  });

  factory NotificationAlertModel.fromEvent({
    required NotificationEventType type,
    required ReportModel report,
  }) {
    // The status-specific timestamp for this event, falling back to the
    // report's createdAt when that field isn't set (yet).
    final occurredAt = switch (type) {
      NotificationEventType.newReport => report.createdAt,
      NotificationEventType.dispatched => report.dispatchedAt ?? report.createdAt,
      NotificationEventType.onScene => report.arrivedAt ?? report.createdAt,
      NotificationEventType.resolved => report.resolvedAt ?? report.createdAt,
    };

    return NotificationAlertModel(
      id: _deterministicId(type, report),
      reportId: report.reportID,
      type: type,
      // The service this station handles, which for a secondary service
      // isn't the report's primary incidentType.
      emergencyType: report.response?.serviceType ?? report.emergencyType,
      reportType: report.reportType,
      referenceNumber: report.referenceNumber,
      description: report.description,
      assignedResponderName: report.assignedResponderName,
      occurredAt: occurredAt,
    );
  }

  /// The ID doubles as the Firestore document ID, so it must be the SAME for
  /// the same real-world event. That way a re-subscribe / snapshot replay
  /// (e.g. after logging back in) maps onto the existing document instead of
  /// creating a duplicate log entry or resetting its read state.
  ///
  /// A redispatch (dispatched -> released -> dispatched) still gets its own
  /// entry because [ReportModel.dispatchedAt] differs between dispatches.
  static String _deterministicId(NotificationEventType type, ReportModel report) {
    final dispatchedMs = report.dispatchedAt?.millisecondsSinceEpoch ?? 0;
    final resolvedMs = report.resolvedAt?.millisecondsSinceEpoch ?? 0;

    return switch (type) {
      NotificationEventType.newReport => '${report.reportID}_newReport',
      NotificationEventType.dispatched =>
        '${report.reportID}_dispatched_$dispatchedMs',
      // Tied to the dispatch it belongs to.
      NotificationEventType.onScene => '${report.reportID}_onScene_$dispatchedMs',
      NotificationEventType.resolved => '${report.reportID}_resolved_$resolvedMs',
    };
  }

  /// Event-specific, human-readable line for the banner and the log.
  String get message {
    switch (type) {
      case NotificationEventType.newReport:
        return 'A new report has been assigned to your department.';
      case NotificationEventType.dispatched:
        return assignedResponderName.isNotEmpty
            ? '$assignedResponderName was dispatched to this incident.'
            : 'A responder was dispatched to this incident.';
      case NotificationEventType.onScene:
        return assignedResponderName.isNotEmpty
            ? '$assignedResponderName is now on scene.'
            : 'A responder is now on scene.';
      case NotificationEventType.resolved:
        return 'Report $referenceNumber has been resolved.';
    }
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'reportId': reportId,
        'type': type.name,
        'emergencyType': emergencyType.name,
        'reportType': reportType.name,
        'referenceNumber': referenceNumber,
        'description': description,
        'assignedResponderName': assignedResponderName,
        // Epoch millis keeps the model free of cloud_firestore types and
        // sorts correctly in an orderBy query.
        'occurredAt': occurredAt.millisecondsSinceEpoch,
        'isRead': isRead,
      };

  /// Like [fromMap], but returns null for anything the dispatcher log no
  /// longer shows: a `type` that isn't a [NotificationEventType] (this
  /// includes legacy prank alerts such as `prank` / `prank_warning`) or a
  /// malformed document. Use this when reading the persisted log.
  static NotificationAlertModel? tryFromMap(Map<String, dynamic> map) {
    final rawType = map['type'];
    if (rawType is! String) return null;

    final known = NotificationEventType.values.any((t) => t.name == rawType);
    if (!known) return null;

    try {
      return NotificationAlertModel.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  factory NotificationAlertModel.fromMap(Map<String, dynamic> map) {
    return NotificationAlertModel(
      id: map['id'] as String,
      reportId: map['reportId'] as String,
      type: NotificationEventType.values.byName(map['type'] as String),
      emergencyType:
          EmergencyType.values.byName(map['emergencyType'] as String),
      reportType: ReportType.values.byName(map['reportType'] as String),
      referenceNumber: map['referenceNumber'] as String? ?? '',
      description: map['description'] as String? ?? '',
      assignedResponderName: map['assignedResponderName'] as String? ?? '',
      occurredAt: DateTime.fromMillisecondsSinceEpoch(map['occurredAt'] as int),
      isRead: map['isRead'] as bool? ?? false,
    );
  }

  NotificationAlertModel copyWith({bool? isRead}) {
    return NotificationAlertModel(
      id: id,
      reportId: reportId,
      type: type,
      emergencyType: emergencyType,
      reportType: reportType,
      referenceNumber: referenceNumber,
      description: description,
      assignedResponderName: assignedResponderName,
      occurredAt: occurredAt,
      isRead: isRead ?? this.isRead,
    );
  }
}