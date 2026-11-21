import 'dart:math' as math;

import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/utils/angeles_city_bounds.dart';

/// What the "All Incidents" map button should frame: either [bounds] (two or
/// more distinct points) or a single [point] (everything sits on one spot).
class MapFitTarget {
  final LatLngBounds? bounds;
  final LatLng? point;

  /// How many incident pins are inside the target (the station is not
  /// counted).
  final int incidentCount;

  final bool includesStation;

  const MapFitTarget({
    this.bounds,
    this.point,
    required this.incidentCount,
    required this.includesStation,
  }) : assert((bounds == null) != (point == null));
}

/// Points closer than this (in degrees, about 55 m) in both directions are
/// framed as one spot, because a bounds that small would zoom to the maximum.
const double _singleSpotDegrees = 0.0005;

/// Works out the view that shows every incident in [incidents] together with
/// the [station] marker.
///
/// Angeles City geofence: only points inside [AngelesCityBounds] are used, so
/// a stray report with bad coordinates (or the Manila fallback location when
/// the station's own is unknown, which the caller passes as null) can never
/// stretch the view beyond the city the camera is locked to.
///
/// Returns null when there is nothing inside the city to frame.
MapFitTarget? computeAllIncidentsFit({
  required Iterable<LatLng> incidents,
  LatLng? station,
}) {
  final points = <LatLng>[
    for (final point in incidents)
      if (AngelesCityBounds.contains(point)) point,
  ];
  final incidentCount = points.length;

  final includesStation = station != null && AngelesCityBounds.contains(station);

  if (includesStation) points.add(station);

  if (points.isEmpty) return null;

  var south = points.first.latitude;
  var north = south;
  var west = points.first.longitude;
  var east = west;

  for (final p in points) {
    south = math.min(south, p.latitude);
    north = math.max(north, p.latitude);
    west = math.min(west, p.longitude);
    east = math.max(east, p.longitude);
  }

  if (north - south < _singleSpotDegrees && east - west < _singleSpotDegrees) {
    return MapFitTarget(
      point: LatLng((south + north) / 2, (west + east) / 2),
      incidentCount: incidentCount,
      includesStation: includesStation,
    );
  }

  return MapFitTarget(
    bounds: LatLngBounds(
      southwest: LatLng(south, west),
      northeast: LatLng(north, east),
    ),
    incidentCount: incidentCount,
    includesStation: includesStation,
  );
}
