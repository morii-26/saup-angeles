import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Distance and travel time from a responder to an incident, plus the
/// labels the UI shows for them.
class EtaEstimate {
  const EtaEstimate({required this.distanceMeters, required this.duration});

  /// Estimated road distance (straight line x [EtaCalculator.roadFactor]).
  final double distanceMeters;
  final Duration duration;

  /// Close enough that the responder is effectively on scene.
  bool get isArriving => distanceMeters < EtaCalculator.arrivedMeters;

  /// "1.4 km" from 1000 m up, otherwise whole metres ("350 m").
  String get distanceLabel => distanceMeters >= 1000
      ? '${(distanceMeters / 1000).toStringAsFixed(1)} km'
      : '${distanceMeters.round()} m';

  /// "Arriving now", "Less than 1 min", "~4 min" or "~1h 5m".
  String get durationLabel {
    if (isArriving) return 'Arriving now';

    final minutes = duration.inSeconds / 60;

    if (minutes < 1) return 'Less than 1 min';

    // Round once, so 59.6 minutes reads "~1h 0m" rather than "~60 min".
    final rounded = minutes.round();

    if (rounded < 60) return '~$rounded min';

    return '~${rounded ~/ 60}h ${rounded % 60}m';
  }
}

/// Straight-line estimate, not a routing call: no road network, traffic or
/// Directions API is involved. It is meant as a quick "about how long" for
/// the dispatcher, refreshed as the responder moves.
class EtaCalculator {
  const EtaCalculator._();

  /// Roads are longer than the straight line between two points.
  static const double roadFactor = 1.4;

  /// Assumed average travel speed.
  static const double avgSpeedKmh = 30;

  /// Under this (road) distance the responder counts as arrived.
  static const double arrivedMeters = 50;

  static EtaEstimate estimate(LatLng responder, LatLng incident) {
    final straight = Geolocator.distanceBetween(
      responder.latitude,
      responder.longitude,
      incident.latitude,
      incident.longitude,
    );
    final roadMeters = straight * roadFactor;
    final seconds = (roadMeters / (avgSpeedKmh * 1000 / 3600)).round();

    return EtaEstimate(
      distanceMeters: roadMeters,
      duration: Duration(seconds: seconds),
    );
  }
}
