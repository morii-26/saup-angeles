import '/enum/emergency_type.dart';

/// How sure the server is that a discovered place is the existing station.
enum MatchStrength { exact, strong, possible }

/// How sure the server is about the inferred department.
enum ClassificationConfidence { high, medium, low }

/// An existing `emergencyServices` document a discovered place probably is.
class ExistingStationMatch {
  final String stationId;
  final String stationName;
  final MatchStrength strength;

  /// placeId, nameAndLocation, name, nearbySimilarName or nearby.
  final String matchedBy;
  final int? distanceMeters;

  const ExistingStationMatch({
    required this.stationId,
    required this.stationName,
    required this.strength,
    required this.matchedBy,
    required this.distanceMeters,
  });

  factory ExistingStationMatch.fromMap(Map<String, dynamic> map) {
    return ExistingStationMatch(
      stationId: map['stationId'] as String? ?? '',
      stationName: map['stationName'] as String? ?? '',
      strength: MatchStrength.values.firstWhere(
        (s) => s.name == map['strength'],
        orElse: () => MatchStrength.possible,
      ),
      matchedBy: map['matchedBy'] as String? ?? '',
      distanceMeters: (map['distanceMeters'] as num?)?.toInt(),
    );
  }

  /// A short reason for the review list.
  String get explanation => switch (matchedBy) {
        'placeId' => 'Same Google place',
        'nameAndLocation' => 'Same name${_near()}',
        'name' => 'Same name',
        'nearbySimilarName' => 'Similar name${_near()}',
        _ => 'Station ${distanceMeters ?? 0} m away',
      };

  String _near() => distanceMeters == null ? '' : ', $distanceMeters m away';
}

/// One place Google returned, ready for the review dialog.
class DiscoveredStation {
  final String placeId;
  final String name;
  final String address;
  final double latitude;
  final double longitude;

  /// Canonical digits the app stores, or '' when Google had none (or one the
  /// app would not accept).
  final String contactNumber;

  /// The number as Google formatted it, for display.
  final String phoneRaw;
  final String websiteUri;
  final String primaryType;
  final EmergencyType inferredType;
  final ClassificationConfidence confidence;
  final String reason;

  /// False for places inside the bounding box whose address does not say
  /// Angeles (the box also takes in parts of neighbouring towns).
  final bool addressMentionsAngeles;
  final ExistingStationMatch? match;

  const DiscoveredStation({
    required this.placeId,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.contactNumber,
    required this.phoneRaw,
    required this.websiteUri,
    required this.primaryType,
    required this.inferredType,
    required this.confidence,
    required this.reason,
    required this.addressMentionsAngeles,
    required this.match,
  });

  /// Null when the department is unknown, so one odd record cannot break the
  /// whole list.
  static DiscoveredStation? tryFromMap(Map<String, dynamic> map) {
    final type = tryParseEmergencyType(map['type'] as String?);
    final lat = (map['latitude'] as num?)?.toDouble();
    final lng = (map['longitude'] as num?)?.toDouble();
    final placeId = map['placeId'] as String? ?? '';

    if (type == null || lat == null || lng == null || placeId.isEmpty) {
      return null;
    }

    final match = map['match'];

    return DiscoveredStation(
      placeId: placeId,
      name: map['name'] as String? ?? '',
      address: map['address'] as String? ?? '',
      latitude: lat,
      longitude: lng,
      contactNumber: map['contactNumber'] as String? ?? '',
      phoneRaw: map['phoneRaw'] as String? ?? '',
      websiteUri: map['websiteUri'] as String? ?? '',
      primaryType: map['primaryType'] as String? ?? '',
      inferredType: type,
      confidence: ClassificationConfidence.values.firstWhere(
        (c) => c.name == map['confidence'],
        orElse: () => ClassificationConfidence.low,
      ),
      reason: map['reason'] as String? ?? '',
      addressMentionsAngeles: map['addressMentionsAngeles'] as bool? ?? true,
      match: match is Map
          ? ExistingStationMatch.fromMap(Map<String, dynamic>.from(match))
          : null,
    );
  }
}

class DiscoveryStats {
  final int requests;
  final int returned;
  final int droppedClosed;
  final int droppedOutsideBounds;
  final int droppedUnrecognised;

  const DiscoveryStats({
    this.requests = 0,
    this.returned = 0,
    this.droppedClosed = 0,
    this.droppedOutsideBounds = 0,
    this.droppedUnrecognised = 0,
  });

  factory DiscoveryStats.fromMap(Map<String, dynamic> map) {
    int n(String key) => (map[key] as num?)?.toInt() ?? 0;

    return DiscoveryStats(
      requests: n('requests'),
      returned: n('returned'),
      droppedClosed: n('droppedClosed'),
      droppedOutsideBounds: n('droppedOutsideBounds'),
      droppedUnrecognised: n('droppedUnrecognised'),
    );
  }
}

class DiscoveryResult {
  final List<DiscoveredStation> stations;
  final DiscoveryStats stats;

  /// Steps that failed while others succeeded (the list may be incomplete).
  final List<String> warnings;

  const DiscoveryResult({
    required this.stations,
    required this.stats,
    required this.warnings,
  });
}

enum ImportAction { create, link }

/// What the Super Admin chose for one discovered place.
class StationImportItem {
  final ImportAction action;
  final DiscoveredStation station;

  /// The department for a new station.
  final EmergencyType type;

  /// Optional custom Station ID for a new station (blank = auto).
  final String stationId;

  /// The existing station to attach the Google place to ([ImportAction.link]).
  final String linkStationId;

  const StationImportItem({
    required this.action,
    required this.station,
    required this.type,
    this.stationId = '',
    this.linkStationId = '',
  });

  Map<String, dynamic> toMap() => {
        'action': action.name,
        'placeId': station.placeId,
        'name': station.name,
        'address': station.address,
        'latitude': station.latitude,
        'longitude': station.longitude,
        'contactNumber': station.contactNumber,
        'primaryType': station.primaryType,
        'websiteUri': station.websiteUri,
        'type': type.name,
        'stationId': stationId,
        'linkStationId': linkStationId,
      };
}

enum ImportStatus { created, linked, skipped, failed }

class StationImportOutcome {
  final String placeId;
  final ImportStatus status;
  final String stationId;
  final String message;

  const StationImportOutcome({
    required this.placeId,
    required this.status,
    required this.stationId,
    required this.message,
  });

  factory StationImportOutcome.fromMap(Map<String, dynamic> map) {
    return StationImportOutcome(
      placeId: map['placeId'] as String? ?? '',
      status: ImportStatus.values.firstWhere(
        (s) => s.name == map['status'],
        orElse: () => ImportStatus.failed,
      ),
      stationId: map['stationId'] as String? ?? '',
      message: map['message'] as String? ?? '',
    );
  }
}

class StationImportResult {
  final String batchId;
  final List<StationImportOutcome> outcomes;

  const StationImportResult({required this.batchId, required this.outcomes});

  int count(ImportStatus status) =>
      outcomes.where((o) => o.status == status).length;
}
