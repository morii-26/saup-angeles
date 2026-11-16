import 'package:flutter_riverpod/flutter_riverpod.dart';
import '/providers/clock_provider.dart';
import '/services/clock/app_clock.dart';

import '/enum/shift_owner_type.dart';
import '/models/responder_model.dart';
import '/models/shift_exception_model.dart';
import '/models/shift_model.dart';
import '/models/team_model.dart';
import '/utils/duty_schedule.dart';
import 'allowed_roles_provider.dart';
import 'auth_provider.dart';
import 'dispatch_provider.dart';
import 'shift_repository_provider.dart';
import 'team_provider.dart';

export 'shift_repository_provider.dart';

/// "Now", refreshed every 30 seconds, so the Schedule tab's "on duty now"
/// numbers move on their own when a shift starts or ends.
final scheduleClockProvider = StreamProvider.autoDispose<DateTime>((ref) async* {
  // Restart straight away when the person changes the app clock.
  ref.watch(clockRevisionProvider);

  yield AppClock.now();

  yield* Stream.periodic(const Duration(seconds: 30), (_) => AppClock.now());
});

/// Everyone who can be given a shift: active responder profiles of this
/// department and station, including profiles without a login and partner
/// officers (the buddy system). Unlike team members, partners are included:
/// they cannot be on a team, so they get personal shifts.
final schedulableRespondersProvider = Provider.autoDispose<List<ResponderModel>>((
  ref,
) {
  final responders = ref.watch(dispatchProvider.select((s) => s.responders));
  final allowedRoles = ref.watch(allowedRolesProvider);
  final agencyId = ref.watch(
    currentDispatcherProvider.select((d) => d?.assignedAgencyID ?? ''),
  );

  final eligible = responders.where((r) {
    return r.isActive &&
        allowedRoles.contains(r.role) &&
        (agencyId.isEmpty || r.assignedAgencyID == agencyId);
  }).toList();

  eligible.sort(
    (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
  );

  return eligible;
});

/// A name for a dropdown: partner officers are marked so they are not
/// mistaken for a login responder of the same name.
String scheduleResponderName(ResponderModel r) =>
    r.isPartner ? '${r.fullName} (partner)' : r.fullName;

/// Names for the owners of shifts and exceptions (teams and responders).
class ScheduleOwners {
  final Map<String, String> teams;
  final Map<String, String> responders;

  /// Ids of the responders that are partner officers.
  final Set<String> partnerIds;

  const ScheduleOwners({
    required this.teams,
    required this.responders,
    this.partnerIds = const {},
  });

  String label(ShiftOwnerType type, String id) {
    if (type == ShiftOwnerType.team) return teams[id] ?? 'Deleted team';

    return responders[id] ?? 'Unknown responder';
  }
}

final scheduleOwnersProvider = Provider.autoDispose<ScheduleOwners>((ref) {
  final teams = ref.watch(teamsByIdProvider);
  final responders = ref.watch(dispatchProvider.select((s) => s.responders));

  return ScheduleOwners(
    teams: {for (final t in teams.values) t.id: t.teamName},
    responders: {for (final r in responders) r.id: r.fullName},
    partnerIds: {
      for (final r in responders)
        if (r.isPartner) r.id,
    },
  );
});

/// One responder's place in the schedule right now.
class DutyRosterEntry {
  final ResponderModel responder;
  final TeamModel? team;
  final DutyDecision decision;

  /// False when neither the responder's team nor the responder has a shift.
  final bool hasSchedule;

  const DutyRosterEntry({
    required this.responder,
    required this.team,
    required this.decision,
    required this.hasSchedule,
  });
}

/// Every real responder account of the station with what the schedule says
/// about them right now: on duty first, then by name. This is the schedule's
/// view only; it does not read or write `responders.isOnDuty`.
final dutyRosterProvider = Provider.autoDispose<List<DutyRosterEntry>>((ref) {
  final now = ref.watch(scheduleClockProvider).value ?? AppClock.now();
  final shifts = ref.watch(shiftsProvider).value ?? const <ShiftModel>[];
  final exceptions =
      ref.watch(shiftExceptionsProvider).value ?? const <ShiftExceptionModel>[];
  final responders = ref.watch(schedulableRespondersProvider);
  final teams = ref.watch(teamsByIdProvider);

  final teamsWithShift = {
    for (final s in shifts)
      if (s.ownerType == ShiftOwnerType.team) s.ownerID,
  };
  final peopleWithShift = {
    for (final s in shifts)
      if (s.ownerType == ShiftOwnerType.responder) s.ownerID,
  };

  final entries = [
    for (final r in responders)
      DutyRosterEntry(
        responder: r,
        team: teams[r.teamID],
        decision: evaluateDuty(
          now: now,
          responderId: r.id,
          teamId: r.teamID,
          shifts: shifts,
          exceptions: exceptions,
        ),
        hasSchedule:
            peopleWithShift.contains(r.id) ||
            (r.teamID.isNotEmpty && teamsWithShift.contains(r.teamID)),
      ),
  ];

  entries.sort((a, b) {
    if (a.decision.onDuty != b.decision.onDuty) {
      return a.decision.onDuty ? -1 : 1;
    }

    return a.responder.fullName.toLowerCase().compareTo(
      b.responder.fullName.toLowerCase(),
    );
  });

  return entries;
});
