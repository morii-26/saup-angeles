import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/admin/place_result.dart';

const Object _noChange = Object();

class LocationPickerState {
  /// The chosen station location, or null until one is picked.
  final LatLng? point;

  /// Formatted address for [point] (from a search result or reverse
  /// geocode). The form copies it into the address field whenever
  /// [addressVersion] changes, so picking the same place twice still
  /// refreshes the field.
  final String? address;
  final int addressVersion;

  /// Bumped when the map camera should fly to [point] (search result
  /// picked, or coordinates typed). Not bumped for taps/drags: the user is
  /// already looking there.
  final int focusToken;

  final List<PlaceResult> results;
  final bool isSearching;
  final bool isLookingUpAddress;

  /// Search/lookup feedback ("No places found", network errors).
  final String? message;

  const LocationPickerState({
    this.point,
    this.address,
    this.addressVersion = 0,
    this.focusToken = 0,
    this.results = const [],
    this.isSearching = false,
    this.isLookingUpAddress = false,
    this.message,
  });

  LocationPickerState copyWith({
    Object? point = _noChange,
    Object? address = _noChange,
    int? addressVersion,
    int? focusToken,
    List<PlaceResult>? results,
    bool? isSearching,
    bool? isLookingUpAddress,
    Object? message = _noChange,
  }) {
    return LocationPickerState(
      point: identical(point, _noChange) ? this.point : point as LatLng?,
      address:
          identical(address, _noChange) ? this.address : address as String?,
      addressVersion: addressVersion ?? this.addressVersion,
      focusToken: focusToken ?? this.focusToken,
      results: results ?? this.results,
      isSearching: isSearching ?? this.isSearching,
      isLookingUpAddress: isLookingUpAddress ?? this.isLookingUpAddress,
      message: identical(message, _noChange) ? this.message : message as String?,
    );
  }
}
