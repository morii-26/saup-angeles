import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/models/vehicle_model.dart';
import '/state/vehicle_state.dart';
import '/viewmodels/vehicle_viewmodel.dart';
import 'team_provider.dart';
import 'vehicle_repository_provider.dart';

export 'vehicle_repository_provider.dart';

final vehicleProvider = NotifierProvider<VehicleViewModel, VehicleState>(
  VehicleViewModel.new,
);

/// The dispatcher's vehicles by id: for the Vehicle column, the details
/// dialog, the crew dialog and the dispatch preview.
final vehiclesByIdProvider = Provider<Map<String, VehicleModel>>((ref) {
  final vehicles = ref.watch(vehicleProvider.select((s) => s.vehicles));

  return {for (final vehicle in vehicles) vehicle.id: vehicle};
});

/// Responders a dispatcher may put on a vehicle crew: the same people who
/// may join a team (real, active accounts of this department and station,
/// never partner officers).
final vehicleEligibleRespondersProvider = Provider<List<ResponderModel>>(
  (ref) => ref.watch(teamEligibleRespondersProvider),
);
