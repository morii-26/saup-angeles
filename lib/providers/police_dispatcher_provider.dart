import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import 'auth_provider.dart';

/// True when the signed-in dispatcher belongs to the police department.
/// Gates the police-only Emergency / Non-Emergency and Concern Type
/// filters on both the Live Incidents and Reports tabs.
final isPoliceDispatcherProvider = Provider<bool>((ref) {
  return ref.watch(
    currentDispatcherProvider.select(
      (dispatcher) => dispatcher?.department == EmergencyType.police,
    ),
  );
});