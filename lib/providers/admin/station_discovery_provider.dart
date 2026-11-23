import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/repositories/admin/functions_station_discovery_repository.dart';
import '/repositories/admin/station_discovery_repository.dart';
import '/state/admin/station_discovery_state.dart';
import '/viewmodels/admin/station_discovery_viewmodel.dart';

final stationDiscoveryRepositoryProvider =
    Provider<StationDiscoveryRepository>((ref) {
  return FunctionsStationDiscoveryRepository();
});

/// One discovery session per open dialog. Disposed on close, so reopening
/// starts clean and never re-spends API quota by itself.
final stationDiscoveryProvider = NotifierProvider.autoDispose<
    StationDiscoveryViewModel, StationDiscoveryState>(
  StationDiscoveryViewModel.new,
);
