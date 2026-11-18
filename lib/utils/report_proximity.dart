import '/models/report_model.dart';

/// How crowded the area around a report is, measured in different PEOPLE who
/// reported the same kind of incident nearby.
enum ProximityLevel {
  /// Alone, or with one other person: default row styling.
  low,

  /// A small cluster: tinted row.
  moderate,

  /// [ProximityConfig.highClusterSize] people or more: pulsing highlight.
  high,
}

/// The thresholds of the row styling, in one place.
///
/// What counts as "nearby" is NOT decided here: the routing Cloud Function
/// counts it on the server (same incident type, within 300 m, in the last
/// hour, each person once, flagged accounts and prank reports left out) and
/// writes the result to `reports.nearbyReportCount`. See
/// kClusterRadiusMeters / kClusterWindow in duplicate_report_finder.dart.
class ProximityConfig {
  const ProximityConfig({
    this.moderateClusterSize = 3,
    this.highClusterSize = 6,
  });

  /// People reporting (the reporter included) for a moderate tint.
  final int moderateClusterSize;

  /// People reporting (the reporter included) for the pulse. 6 means "more
  /// than 5 people".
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

  /// OTHER people who reported this incident (`nearbyReportCount`).
  final int nearby;
  final ProximityLevel level;

  /// People who reported it, this reporter included.
  int get clusterSize => nearby + 1;

  static const alone = ProximityInfo(nearby: 0, level: ProximityLevel.low);
}

/// The density of [report], from the server-written count on the report
/// itself. Nothing is computed on the client.
ProximityInfo proximityFor(
  ReportModel report, {
  ProximityConfig config = ProximityConfig.standard,
}) {
  final nearby = report.nearbyReportCount;

  return ProximityInfo(
    nearby: nearby,
    level: config.levelFor(nearby + 1),
  );
}
