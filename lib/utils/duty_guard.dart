import '/enum/responder_availability.dart';
import '/models/responder_model.dart';

/// Shown when a dispatcher tries to take the last On Duty responder off duty.
const String kLastOnDutyMessage =
    'At least one responder must remain On Duty at all times.';

/// True for a responder who can actually take a dispatch: a real account with
/// a login. Partner officers (buddy pairing only) and non-loginable profiles
/// cannot respond on their own, so they neither count towards the minimum nor
/// are protected by it.
bool countsTowardOnDutyMinimum(ResponderModel responder) =>
    !responder.isPartner && responder.canLogin;

/// On Duty or On Incident, exactly as the Responders table shows it (an
/// on-incident responder is still clocked in). Off Duty and deactivated
/// accounts are not.
bool isClockedIn(ResponderModel responder) =>
    responder.availability != ResponderAvailability.offDuty;

/// Number of responders of [target]'s station (department-wide when the
/// target has no station, like the repository) who are clocked in, [target]
/// included.
int onDutyCountFor(ResponderModel target, Iterable<ResponderModel> all) {
  return all
      .where(
        (r) =>
            countsTowardOnDutyMinimum(r) &&
            isClockedIn(r) &&
            (target.assignedAgencyID.isEmpty ||
                r.assignedAgencyID == target.assignedAgencyID),
      )
      .length;
}

/// True when switching [target] off duty would leave nobody on duty: they
/// are the only clocked-in responder of their station. [all] is the live
/// responder list.
bool wouldLeaveNoOneOnDuty(
  ResponderModel target,
  Iterable<ResponderModel> all,
) {
  if (!countsTowardOnDutyMinimum(target) || !isClockedIn(target)) {
    return false;
  }

  // [target] itself is clocked in, so it is one of the counted responders.
  final others = all.where((r) => r.id != target.id);

  return onDutyCountFor(target, others) == 0;
}
