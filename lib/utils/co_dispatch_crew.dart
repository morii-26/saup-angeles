import '/models/responder_model.dart';
import '/models/vehicle_model.dart';

/// A vehicle-mate who will not be sent with the primary, and why.
class HeldCrewMember {
  final ResponderModel responder;
  final String reason;

  const HeldCrewMember({required this.responder, required this.reason});
}

/// Who goes with a responder when they are dispatched, as far as the client
/// can tell from its live lists: the same rules the dispatch transaction
/// applies, so the dispatcher sees the outcome BEFORE confirming. The
/// transaction re-checks everything and is the authority.
class CrewPreview {
  final VehicleModel vehicle;

  /// Crew members who will be dispatched with the primary.
  final List<ResponderModel> going;

  /// Crew members who will not, with the reason.
  final List<HeldCrewMember> held;

  const CrewPreview({
    required this.vehicle,
    required this.going,
    required this.held,
  });
}

/// Null when [primary] has no vehicle, the vehicle is unknown, or the vehicle
/// no longer lists them (a stale `assignedVehicleID`): then it is a solo
/// dispatch.
CrewPreview? previewCrew({
  required ResponderModel primary,
  required VehicleModel? vehicle,
  required List<ResponderModel> responders,
}) {
  if (vehicle == null || !vehicle.hasCrewMember(primary.id)) return null;

  final byId = {for (final r in responders) r.id: r};
  final going = <ResponderModel>[];
  final held = <HeldCrewMember>[];

  for (final id in vehicle.responderIDs) {
    if (id == primary.id) continue;

    final mate = byId[id];

    // Not in the live list (e.g. another station's, or just deleted).
    if (mate == null || mate.isPartner) continue;

    if (!mate.isActive) {
      held.add(HeldCrewMember(responder: mate, reason: 'Account is inactive'));
    } else if (mate.isOnIncident) {
      held.add(
        HeldCrewMember(responder: mate, reason: 'On another incident'),
      );
    } else if (!mate.isOnDuty || !mate.isAvailable) {
      held.add(HeldCrewMember(responder: mate, reason: 'Off duty'));
    } else {
      going.add(mate);
    }
  }

  return CrewPreview(vehicle: vehicle, going: going, held: held);
}
