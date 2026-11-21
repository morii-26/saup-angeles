import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/models/admin/place_result.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/services/geocoding/geocoding_service.dart';
import '/state/admin/location_picker_state.dart';

class LocationPickerViewModel extends Notifier<LocationPickerState> {
  DateTime? _lastRequestAt;
  int _lookupSeq = 0;

  @override
  LocationPickerState build() => const LocationPickerState();

  /// Seeds the picker when editing a service that already has a location.
  void init(LatLng? point) {
    if (point == null) return;
    state = state.copyWith(point: point);
  }

  Future<void> search(String query) async {
    final text = query.trim();

    if (text.length < 3) {
      state = state.copyWith(
        results: const [],
        message: 'Type at least 3 characters.',
      );
      return;
    }

    state = state.copyWith(isSearching: true, message: null);

    try {
      await _respectRateLimit();

      final results = await ref.read(geocodingServiceProvider).search(text);

      if (!ref.mounted) return;

      state = state.copyWith(
        isSearching: false,
        results: results,
        message: results.isEmpty
            ? 'No places found. Try adding the city or barangay.'
            : null,
      );
    } on GeocodingException catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isSearching: false,
        results: const [],
        message: e.message,
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isSearching: false,
        results: const [],
        message: 'Search failed. Try again.',
      );
    }
  }

  /// A search result was chosen: centre on it, drop the marker, and hand the
  /// formatted address to the form.
  void selectResult(PlaceResult result) {
    // A late reverse lookup from an earlier tap must not overwrite this.
    _lookupSeq++;

    state = state.copyWith(
      point: LatLng(result.latitude, result.longitude),
      address: result.displayName,
      addressVersion: state.addressVersion + 1,
      focusToken: state.focusToken + 1,
      results: const [],
      isLookingUpAddress: false,
      message: null,
    );
  }

  /// Shows [message] under the search bar without moving the pin (for
  /// example "that spot is outside Angeles City").
  void notify(String message) {
    state = state.copyWith(message: message);
  }

  void clearResults() {
    state = state.copyWith(results: const [], message: null);
  }

  /// The admin tapped the map or dropped the marker: move the pin, then try
  /// to fill in the address for that spot.
  Future<void> setPointFromMap(LatLng point) =>
      _movePoint(point, focusMap: false);

  /// The admin typed valid coordinates: move the pin AND fly the camera
  /// there (they may be looking at the form, not the map), then fill in the
  /// address the same way.
  Future<void> setPointFromCoordinates(LatLng point) =>
      _movePoint(point, focusMap: true);

  /// The marker is being dragged: keep the point (and so the Latitude /
  /// Longitude fields) in step with it, without calling the geocoder on every
  /// frame. The drop (setPointFromMap) looks the address up once.
  void previewPoint(LatLng point) {
    // A lookup still in flight belongs to the old spot.
    _lookupSeq++;

    state = state.copyWith(
      point: point,
      results: const [],
      isLookingUpAddress: false,
      message: null,
    );
  }

  Future<void> _movePoint(LatLng point, {required bool focusMap}) async {
    final seq = ++_lookupSeq;

    state = state.copyWith(
      point: point,
      focusToken: focusMap ? state.focusToken + 1 : state.focusToken,
      results: const [],
      isLookingUpAddress: true,
      message: null,
    );

    try {
      await _respectRateLimit();

      if (!ref.mounted || seq != _lookupSeq) return;

      final address = await ref
          .read(geocodingServiceProvider)
          .reverse(point.latitude, point.longitude);

      if (!ref.mounted || seq != _lookupSeq) return;

      state = state.copyWith(
        isLookingUpAddress: false,
        address: address ?? state.address,
        addressVersion:
            address == null ? state.addressVersion : state.addressVersion + 1,
        message: address == null
            ? 'No address found here. Type it in manually.'
            : null,
      );
    } catch (_) {
      if (!ref.mounted || seq != _lookupSeq) return;
      state = state.copyWith(
        isLookingUpAddress: false,
        message: 'Could not look up the address. Type it in manually.',
      );
    }
  }

  /// Nominatim's public instance allows 1 request per second.
  Future<void> _respectRateLimit() async {
    final last = _lastRequestAt;

    if (last != null) {
      final wait = const Duration(seconds: 1) - DateTime.now().difference(last);
      if (wait > Duration.zero) await Future<void>.delayed(wait);
    }

    _lastRequestAt = DateTime.now();
  }
}
