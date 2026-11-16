import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/providers/admin/emergency_service_provider.dart';
import '/providers/auth_provider.dart';

/// Why a [StationLocation] has (or hasn't) got coordinates.
enum StationLocationStatus {
  /// The `emergencyServices` snapshot hasn't arrived yet.
  loading,

  /// Coordinates read from the station's `location` field.
  ready,

  /// The signed-in account has no `serviceID` / `assignedAgencyID`.
  noStation,

  /// The station document doesn't exist, or it has no `location` (legacy
  /// documents saved before the field was required).
  missingLocation,

  /// The `emergencyServices` stream failed and nothing is cached.
  error,
}

/// The fixed position of the signed-in dispatcher's own station, taken from
/// its `emergencyServices/{serviceID}.location` GeoPoint. This replaces the
/// browser / device geolocation for everything on the dispatcher map.
class StationLocation {
  final StationLocationStatus status;
  final String stationId;
  final String stationName;
  final LatLng? position;

  const StationLocation({
    required this.status,
    this.stationId = '',
    this.stationName = '',
    this.position,
  });

  bool get isReady => status == StationLocationStatus.ready && position != null;

  // Value equality matters: this provider re-evaluates whenever ANY station
  // document changes, and listeners (the map camera) must only react when
  // THIS station's coordinates actually changed.
  @override
  bool operator ==(Object other) =>
      other is StationLocation &&
      other.status == status &&
      other.stationId == stationId &&
      other.stationName == stationName &&
      other.position?.latitude == position?.latitude &&
      other.position?.longitude == position?.longitude;

  @override
  int get hashCode => Object.hash(
        status,
        stationId,
        stationName,
        position?.latitude,
        position?.longitude,
      );
}

/// The signed-in dispatcher's station coordinates (live: a Super Admin
/// moving the station pin updates the dispatcher's map without a reload).
final stationLocationProvider = Provider<StationLocation>((ref) {
  final stationId = ref.watch(
    currentDispatcherProvider.select((d) => d?.assignedAgencyID.trim() ?? ''),
  );

  if (stationId.isEmpty) {
    return const StationLocation(status: StationLocationStatus.noStation);
  }

  final services = ref.watch(emergencyServicesProvider);
  final list = services.value;

  if (list == null) {
    return StationLocation(
      status: services.hasError
          ? StationLocationStatus.error
          : StationLocationStatus.loading,
      stationId: stationId,
    );
  }

  for (final service in list) {
    if (service.id != stationId) continue;

    final geo = service.location;

    if (geo == null) {
      return StationLocation(
        status: StationLocationStatus.missingLocation,
        stationId: stationId,
        stationName: service.name,
      );
    }

    return StationLocation(
      status: StationLocationStatus.ready,
      stationId: stationId,
      stationName: service.name,
      position: LatLng(geo.latitude, geo.longitude),
    );
  }

  return StationLocation(
    status: StationLocationStatus.missingLocation,
    stationId: stationId,
  );
});
