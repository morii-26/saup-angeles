import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/emergency_service_model.dart';
import '/repositories/admin/emergency_service_repository.dart';
import '/repositories/admin/firestore_emergency_service_repository.dart';
import '/services/geocoding/geocoding_service.dart';
import '/services/geocoding/nominatim_geocoding_service.dart';
import '/state/admin/emergency_service_state.dart';
import '/state/admin/location_picker_state.dart';
import '/viewmodels/admin/emergency_service_viewmodel.dart';
import '/viewmodels/admin/location_picker_viewmodel.dart';

final emergencyServiceRepositoryProvider =
    Provider<EmergencyServiceRepository>((ref) {
  return FirestoreEmergencyServiceRepository();
});

final emergencyServicesProvider =
    StreamProvider<List<EmergencyServiceModel>>((ref) {
  return ref.watch(emergencyServiceRepositoryProvider).watchAll();
});

final emergencyServiceProvider =
    NotifierProvider<EmergencyServiceViewModel, EmergencyServiceState>(
  EmergencyServiceViewModel.new,
);

/// Swap this one line to move to Google Places / Mapbox.
final geocodingServiceProvider = Provider<GeocodingService>((ref) {
  return NominatimGeocodingService();
});

/// One picker per open dialog; disposed when the dialog closes.
final locationPickerProvider =
    NotifierProvider.autoDispose<LocationPickerViewModel, LocationPickerState>(
  LocationPickerViewModel.new,
);
