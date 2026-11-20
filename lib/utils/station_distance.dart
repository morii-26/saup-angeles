import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/models/admin/emergency_service_model.dart';

const _earthRadiusMeters = 6371000.0;

/// Great-circle distance between two points, in meters. The same formula as
/// functions/forward_report.js, so the distance shown while choosing a
/// station matches the one stored on the response.
double haversineMeters(GeoPoint a, GeoPoint b) {
  double rad(double deg) => deg * math.pi / 180;

  final dLat = rad(b.latitude - a.latitude);
  final dLon = rad(b.longitude - a.longitude);

  final h = math.pow(math.sin(dLat / 2), 2) +
      math.cos(rad(a.latitude)) *
          math.cos(rad(b.latitude)) *
          math.pow(math.sin(dLon / 2), 2);

  return 2 * _earthRadiusMeters * math.asin(math.min(1.0, math.sqrt(h)));
}

/// A station that could take a forwarded report, with how far it is from the
/// incident.
class StationCandidate {
  final EmergencyServiceModel station;

  /// Null when the station has no saved location, so it can't be ranked.
  final double? distanceMeters;

  const StationCandidate({required this.station, this.distanceMeters});

  bool get hasDistance => distanceMeters != null;
}

/// The ACTIVE stations of [type], nearest to [origin] first. Stations
/// without a location can't be measured, so they go last (by name) and are
/// never suggested.
///
/// The first element is the suggested one when it [StationCandidate.hasDistance].
///
/// Stations whose id is in [excludeIds] are left out: the forwarding
/// dispatcher's own station, and any station already on the incident.
List<StationCandidate> rankStationsByDistance({
  required GeoPoint origin,
  required Iterable<EmergencyServiceModel> stations,
  required EmergencyType type,
  Set<String> excludeIds = const {},
}) {
  final candidates = <StationCandidate>[
    for (final station in stations)
      if (station.type == type &&
          station.isActive &&
          !excludeIds.contains(station.id))
        StationCandidate(
          station: station,
          distanceMeters: station.location == null
              ? null
              : haversineMeters(origin, station.location!),
        ),
  ];

  candidates.sort((a, b) {
    final da = a.distanceMeters;
    final db = b.distanceMeters;

    if (da != null && db != null) {
      final byDistance = da.compareTo(db);
      if (byDistance != 0) return byDistance;
    } else if (da != null) {
      return -1;
    } else if (db != null) {
      return 1;
    }

    return a.station.name.toLowerCase().compareTo(b.station.name.toLowerCase());
  });

  return candidates;
}

/// "850 m" under a kilometer, otherwise "3.4 km".
String formatDistance(double meters) {
  if (meters < 1000) return '${meters.round()} m';

  return '${(meters / 1000).toStringAsFixed(1)} km';
}
