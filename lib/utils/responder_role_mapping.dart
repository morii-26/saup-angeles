import '../enum/responder_role.dart';
import '/enum/emergency_type.dart';

/// Maps a dispatcher's department to the responder roles they're allowed
/// to create. Kept as a plain function (no Riverpod/Flutter dependency) so
/// it's trivially unit-testable and reusable from both the ViewModel layer
/// (for validation) and a derived provider (for the UI dropdown).
List<ResponderRole> allowedResponderRolesFor(EmergencyType department) {
  switch (department) {
    case EmergencyType.police:
      return const [ResponderRole.policeOfficer];
    case EmergencyType.fire:
      return const [ResponderRole.firefighter];
    case EmergencyType.medical:
      return const [
        ResponderRole.paramedic,
        ResponderRole.emt,
        ResponderRole.rescuePersonnel,
      ];
  }
}