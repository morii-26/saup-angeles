import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import 'auth_provider.dart';

/// True when the signed-in dispatcher belongs to the fire department.
/// Gates the Fire Type filter on both the Live Incidents and Reports tabs.
final isFireDispatcherProvider = Provider<bool>((ref) {
  return ref.watch(
    currentDispatcherProvider.select(
      (dispatcher) => dispatcher?.department == EmergencyType.fire,
    ),
  );
});
