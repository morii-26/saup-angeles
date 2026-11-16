import 'package:google_maps_flutter/google_maps_flutter.dart';

// Sentinel so copyWith can tell "leave this nullable field alone" apart from
// "set it to null".
const Object _noChange = Object();

/// Where the dispatcher pin's coordinates came from.
enum LocationStatus {
  /// The station document hasn't loaded yet; the pin is a placeholder.
  locating,

  /// Coordinates come from the station's `location` in `emergencyServices`.
  station,

  /// No usable station coordinates: showing the default location.
  /// [MapState.locationMessage] says why.
  fallback,
}

class MapState {
  final CameraPosition cameraPosition;

  /// Where the station pin sits. The marker itself is built in the view, so
  /// the ViewModel never touches icons or colours.
  final LatLng stationPosition;

  /// Name of the dispatcher's station (empty until known).
  final String stationName;

  /// Base map style chosen in the layer selector.
  final MapType mapType;

  final bool loading;

  final LocationStatus locationStatus;

  /// Human-readable reason, set when [locationStatus] is
  /// [LocationStatus.fallback].
  final String? locationMessage;

  const MapState({
    required this.cameraPosition,
    required this.stationPosition,
    this.stationName = '',
    this.mapType = MapType.normal,
    this.loading = false,
    this.locationStatus = LocationStatus.locating,
    this.locationMessage,
  });

  MapState copyWith({
    CameraPosition? cameraPosition,
    LatLng? stationPosition,
    String? stationName,
    MapType? mapType,
    bool? loading,
    LocationStatus? locationStatus,
    Object? locationMessage = _noChange,
  }) {
    return MapState(
      cameraPosition: cameraPosition ?? this.cameraPosition,
      stationPosition: stationPosition ?? this.stationPosition,
      stationName: stationName ?? this.stationName,
      mapType: mapType ?? this.mapType,
      loading: loading ?? this.loading,
      locationStatus: locationStatus ?? this.locationStatus,
      locationMessage: identical(locationMessage, _noChange)
          ? this.locationMessage
          : locationMessage as String?,
    );
  }
}
