import '/enum/emergency_type.dart';

/// What the `forwardReport` Cloud Function did: the response it created.
class ForwardReportResult {
  final EmergencyType service;
  final String agencyId;
  final String agencyName;

  /// Straight-line distance from the incident to the station, in meters.
  /// Null when the station has no saved location.
  final double? distanceMeters;

  const ForwardReportResult({
    required this.service,
    required this.agencyId,
    required this.agencyName,
    this.distanceMeters,
  });

  factory ForwardReportResult.fromMap(Map<String, dynamic> map) {
    return ForwardReportResult(
      service: tryParseEmergencyType(map['serviceType'] as String?) ??
          EmergencyType.medical,
      agencyId: map['agencyId'] as String? ?? '',
      agencyName: map['agencyName'] as String? ?? '',
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble(),
    );
  }
}
