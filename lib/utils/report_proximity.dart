import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';

import '/models/report_model.dart';
import '/utils/station_distance.dart';

/// How crowded the area around a report is.
enum ProximityLevel {
  /// Alone, or with one neighbour: default row styling.
  low,

  /// A small cluster: tinted row.
  moderate,

  /// More than [ProximityConfig.highClusterSize] - 1 reports together:
  /// pulsing highlight.
  high,
}

/// The knobs of the density check, in one place.
class ProximityConfig {
  const ProximityConfig({
    this.radiusMeters = 100,
    this.moderateClusterSize = 3,
    this.highClusterSize = 6,
  });

  /// Two reports are "close" when they are at most this far apart.
  final double radiusMeters;

  /// Reports in the area (counting the report itself) for a moderate tint.
  final int moderateClusterSize;

  /// Reports in the area (counting the report itself) for the pulse. 6 means
  /// "more than 5 reports".
  final int highClusterSize;

  static const standard = ProximityConfig();

  ProximityLevel levelFor(int clusterSize) {
    if (clusterSize >= highClusterSize) return ProximityLevel.high;
    if (clusterSize >= moderateClusterSize) return ProximityLevel.moderate;

    return ProximityLevel.low;
  }
}

/// The density around one report.
class ProximityInfo {
  const ProximityInfo({required this.nearby, required this.level});

  /// OTHER reports within the radius.
  final int nearby;
  final ProximityLevel level;

  /// Reports in the area, the report itself included.
  int get clusterSize => nearby + 1;

  static const alone = ProximityInfo(nearby: 0, level: ProximityLevel.low);
}

bool _hasLocation(ReportModel r) =>
    r.location.latitude != 0 || r.location.longitude != 0;

/// For every report with a recorded location, how many OTHER reports in
/// [reports] are within [ProximityConfig.radiusMeters] of it. Reports with no
/// location (0, 0) are ignored and never counted as neighbours.
///
/// Reports are bucketed into a grid one radius wide, so each report is only
/// compared with those in the 9 surrounding cells instead of with every other
/// report.
Map<String, ProximityInfo> computeProximity(
  Iterable<ReportModel> reports, {
  ProximityConfig config = ProximityConfig.standard,
}) {
  final located = reports.where(_hasLocation).toList();
  if (located.isEmpty) return const {};

  const metersPerDegree = 111320.0;
  final meanLat =
      located.map((r) => r.location.latitude).reduce((a, b) => a + b) /
          located.length;

  final cellLat = config.radiusMeters / metersPerDegree;
  final cellLon = config.radiusMeters /
      (metersPerDegree * math.max(0.01, math.cos(meanLat * math.pi / 180)));

  (int, int) cellOf(GeoPoint p) =>
      ((p.latitude / cellLat).floor(), (p.longitude / cellLon).floor());

  final grid = <(int, int), List<ReportModel>>{};
  for (final r in located) {
    grid.putIfAbsent(cellOf(r.location), () => []).add(r);
  }

  final result = <String, ProximityInfo>{};

  for (final r in located) {
    final (cy, cx) = cellOf(r.location);
    var nearby = 0;

    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final bucket = grid[(cy + dy, cx + dx)];
        if (bucket == null) continue;

        for (final other in bucket) {
          if (other.reportID == r.reportID) continue;

          if (haversineMeters(r.location, other.location) <=
              config.radiusMeters) {
            nearby++;
          }
        }
      }
    }

    result[r.reportID] = ProximityInfo(
      nearby: nearby,
      level: config.levelFor(nearby + 1),
    );
  }

  return result;
}
