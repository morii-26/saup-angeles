import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/models/team_model.dart';
import '/state/team_state.dart';
import '/viewmodels/team_viewmodel.dart';
import 'allowed_roles_provider.dart';
import 'auth_provider.dart';
import 'dispatch_provider.dart';
import 'team_repository_provider.dart';

export 'team_repository_provider.dart';

final teamProvider = NotifierProvider<TeamViewModel, TeamState>(
  TeamViewModel.new,
);

/// The dispatcher's teams by id: for the Team column, the details dialog and
/// the roster.
final teamsByIdProvider = Provider<Map<String, TeamModel>>((ref) {
  final teams = ref.watch(teamProvider.select((s) => s.teams));

  return {for (final team in teams) team.id: team};
});

/// Responders a dispatcher may put on a team: real accounts (never partner
/// officers) that are active, of this department and, when the dispatcher has
/// a station, of this station.
final teamEligibleRespondersProvider = Provider<List<ResponderModel>>((ref) {
  final responders = ref.watch(dispatchProvider.select((s) => s.responders));
  final allowedRoles = ref.watch(allowedRolesProvider);
  final agencyId = ref.watch(
    currentDispatcherProvider.select((d) => d?.assignedAgencyID ?? ''),
  );

  final eligible = responders.where((r) {
    return !r.isPartner &&
        r.isActive &&
        allowedRoles.contains(r.role) &&
        (agencyId.isEmpty || r.assignedAgencyID == agencyId);
  }).toList();

  eligible.sort(
    (a, b) => a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase()),
  );

  return eligible;
});
