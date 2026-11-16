import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/repositories/firestore_vehicle_repository.dart';
import '/repositories/vehicle_repository.dart';
import 'auth_provider.dart';

final vehicleRepositoryProvider = Provider<VehicleRepository?>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) return null;

  return FirestoreVehicleRepository(
    department: dispatcher.department,
    agencyId: dispatcher.assignedAgencyID,
  );
});
