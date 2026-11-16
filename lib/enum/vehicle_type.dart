import 'emergency_type.dart';

/// What kind of vehicle it is. Stored on `vehicles/{id}.type` as [name].
enum VehicleType {
  ambulance('Ambulance'),
  rescueVehicle('Rescue Vehicle'),
  patrolCar('Patrol Car'),
  motorcycle('Motorcycle'),
  van('Van'),
  fireTruck('Fire Truck'),
  tanker('Water Tanker');

  const VehicleType(this.displayName);

  final String displayName;
}

/// Reads a stored type, or null when it is missing or unknown.
VehicleType? tryParseVehicleType(String? value) {
  for (final type in VehicleType.values) {
    if (type.name == value) return type;
  }
  return null;
}

/// The vehicle types a dispatcher of [department] may create. Same idea as
/// allowedResponderRolesFor: UX filtering on the client; keep in sync with
/// nothing server-side (the rules only check that `type` is a string).
List<VehicleType> allowedVehicleTypesFor(EmergencyType department) {
  switch (department) {
    case EmergencyType.medical:
      return const [VehicleType.ambulance, VehicleType.rescueVehicle];
    case EmergencyType.police:
      return const [
        VehicleType.patrolCar,
        VehicleType.motorcycle,
        VehicleType.van,
      ];
    case EmergencyType.fire:
      return const [
        VehicleType.fireTruck,
        VehicleType.rescueVehicle,
        VehicleType.tanker,
      ];
  }
}
