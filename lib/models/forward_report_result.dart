import '/enum/emergency_type.dart';

/// One response the `forwardReport` Cloud Function created.
class ForwardReportResult {
  final EmergencyType service;
  final String agencyId;
  final String agencyName;

  /// The `responses/...` document id that was created.
  final String responseId;

  /// A station of the forwarding dispatcher's OWN department (e.g. Fire to
  /// another Fire station), as opposed to another department.
  final bool sameDepartment;

  /// Straight-line distance from the incident to the station, in meters.
  /// Null when the station has no saved location.
  final double? distanceMeters;

  const ForwardReportResult({
    required this.service,
    required this.agencyId,
    required this.agencyName,
    this.responseId = '',
    this.sameDepartment = false,
    this.distanceMeters,
  });

  factory ForwardReportResult.fromMap(Map<String, dynamic> map) {
    return ForwardReportResult(
      service: tryParseEmergencyType(map['serviceType'] as String?) ??
          EmergencyType.medical,
      agencyId: map['agencyId'] as String? ?? '',
      agencyName: map['agencyName'] as String? ?? '',
      responseId: map['responseId'] as String? ?? '',
      sameDepartment: map['sameDepartment'] == true,
      distanceMeters: (map['distanceMeters'] as num?)?.toDouble(),
    );
  }

  /// Every response a call created (`forwarded` in the function's reply); a
  /// reply without that list is the single-target shape.
  static List<ForwardReportResult> listFromMap(Map<String, dynamic> map) {
    final raw = map['forwarded'];

    if (raw is List && raw.isNotEmpty) {
      return [
        for (final item in raw)
          if (item is Map) ForwardReportResult.fromMap(Map<String, dynamic>.from(item)),
      ];
    }

    return [ForwardReportResult.fromMap(map)];
  }
}

/// A station to forward a report to: the service it belongs to and its id.
class ForwardTarget {
  final EmergencyType service;
  final String agencyId;

  const ForwardTarget({required this.service, required this.agencyId});

  Map<String, String> toMap() => {
        'serviceType': service.name,
        'agencyId': agencyId,
      };
}
