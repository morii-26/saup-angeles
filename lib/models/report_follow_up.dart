import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/enum/report_type.dart';

/// One repeat report that the routing Cloud Function folded into an earlier
/// report of the SAME reporter (`reports/{id}.followUps`, see
/// functions/routing.js in the mobile project).
///
/// The repeat report itself is kept as an audit trail but is never routed, so
/// this entry is how a dispatcher sees what it said. Read-only: the web app
/// never writes `followUps`.
class ReportFollowUp {
  final String reportID;
  final String referenceNumber;
  final ReportType reportType;

  /// Stored as the priority's name (`low` ... `critical`); null when the
  /// repeat carried none.
  final String? priority;
  final String description;
  final String additionalInformation;
  final int victimCount;
  final List<EmergencyType> secondaryServices;
  final String locationDescription;
  final DateTime? createdAt;

  const ReportFollowUp({
    required this.reportID,
    required this.referenceNumber,
    this.reportType = ReportType.normal,
    this.priority,
    this.description = '',
    this.additionalInformation = '',
    this.victimCount = 0,
    this.secondaryServices = const [],
    this.locationDescription = '',
    this.createdAt,
  });

  /// True when the repeat adds something a dispatcher can read.
  bool get hasDetails =>
      description.trim().isNotEmpty || additionalInformation.trim().isNotEmpty;

  factory ReportFollowUp.fromMap(Map<String, dynamic> map) {
    final victims = map['victims'];

    return ReportFollowUp(
      reportID: map['reportID'] as String? ?? '',
      referenceNumber: map['referenceNumber'] as String? ?? '',
      reportType: parseReportType(map['reportType'] as String?),
      priority: map['priority'] as String?,
      description: map['description'] as String? ?? '',
      additionalInformation: map['additionalInformation'] as String? ?? '',
      victimCount: victims is List ? victims.length : 0,
      secondaryServices: [
        for (final s in (map['secondaryServices'] as List<dynamic>? ?? const []))
          if (tryParseEmergencyType(s as String?) case final type?) type,
      ],
      locationDescription: map['locationDescription'] as String? ?? '',
      createdAt: (map['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  /// Reads the `followUps` array, oldest first. Anything that is not a map is
  /// skipped, so one bad entry never hides the others.
  static List<ReportFollowUp> parseAll(Object? raw) {
    if (raw is! List) return const [];

    final parsed = [
      for (final item in raw)
        if (item is Map) ReportFollowUp.fromMap(Map<String, dynamic>.from(item)),
    ];

    parsed.sort((a, b) {
      final x = a.createdAt, y = b.createdAt;
      if (x == null || y == null) return 0;
      return x.compareTo(y);
    });

    return parsed;
  }
}
