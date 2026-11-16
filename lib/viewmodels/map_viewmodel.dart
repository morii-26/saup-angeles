import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'package:capstone_web/providers/station_location_provider.dart';
import 'package:capstone_web/state/map_state.dart';

/// Map state for the Dispatcher dashboard.
///
/// The map is centred on the dispatcher's own station (the `location` of its
/// `emergencyServices` document), never on the browser / device position, so
/// it looks the same from any computer and needs no location permission.
class MapViewModel extends Notifier<MapState> {
  // Manila. Shown only while the station is unknown or has no saved location.
  static const _fallbackLocation = LatLng(14.5995, 120.9842);

  static const _fallbackZoom = 12.0;
  static const _stationZoom = 15.0;

  @override
  MapState build() {
    // Re-centre only when this station's coordinates really change (value
    // equality on StationLocation); a panned map is otherwise left alone.
    ref.listen<StationLocation>(stationLocationProvider, (previous, next) {
      state = _resolve(next, mapType: state.mapType);
    });

    return _resolve(ref.read(stationLocationProvider));
  }

  MapState _resolve(
    StationLocation station, {
    MapType mapType = MapType.normal,
  }) {
    final position = station.position;

    if (station.isReady && position != null) {
      return MapState(
        cameraPosition: CameraPosition(target: position, zoom: _stationZoom),
        stationPosition: position,
        stationName: station.stationName,
        mapType: mapType,
        locationStatus: LocationStatus.station,
      );
    }

    final loading = station.status == StationLocationStatus.loading;

    final String? message;
    switch (station.status) {
      case StationLocationStatus.loading:
        message = null;
      case StationLocationStatus.noStation:
        message = 'No station is assigned to this account.';
      case StationLocationStatus.missingLocation:
        message = 'This station has no saved location. '
            'Ask a Super Admin to set it under Emergency Services.';
      case StationLocationStatus.error:
        message = 'Could not load the station location.';
      case StationLocationStatus.ready:
        message = 'This station has no saved location.';
    }

    return MapState(
      cameraPosition:
          const CameraPosition(target: _fallbackLocation, zoom: _fallbackZoom),
      stationPosition: _fallbackLocation,
      stationName: station.stationName,
      mapType: mapType,
      loading: loading,
      locationStatus:
          loading ? LocationStatus.locating : LocationStatus.fallback,
      locationMessage: message,
    );
  }

  void moveCamera(LatLng target, double zoom) {
    state = state.copyWith(
      cameraPosition: CameraPosition(target: target, zoom: zoom),
    );
  }

  /// Switches the base map (roadmap / satellite / hybrid / terrain).
  void setMapType(MapType type) {
    if (state.mapType == type) return;
    state = state.copyWith(mapType: type);
  }

  void setLoading(bool value) {
    state = state.copyWith(loading: value);
  }
}
