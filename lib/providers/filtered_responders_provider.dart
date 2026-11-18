import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dispatch_provider.dart';
import 'allowed_roles_provider.dart';
import 'team_provider.dart';
import '/models/responder_model.dart';
import '/state/dispatch_state.dart';
import '/utils/responder_search.dart';

final filteredRespondersProvider =
    Provider<List<ResponderModel>>((ref) {
  final state = ref.watch(dispatchProvider);
  final allowedRoles = ref.watch(allowedRolesProvider);

  // Live teams by id, so a search can match each responder's team NAME. Read
  // from the teams stream the Teams card already keeps open (no extra
  // Firestore reads). Watched, so renaming or deleting a team refreshes the
  // results.
  final teamsById = ref.watch(teamsByIdProvider);

  Iterable<ResponderModel> results = state.responders;

  // Department scoping — always applied, independent of the role dropdown
  results = results.where(
    (responder) => allowedRoles.contains(responder.role),
  );

  // Account type (real accounts vs buddy-system partner profiles)
  if (state.accountFilter != null) {
    final wantPartner = state.accountFilter == ResponderAccountFilter.partner;

    results = results.where((responder) => responder.isPartner == wantPartner);
  }

  // Search: name, code, badge, rank, unit, email, phone, or TEAM NAME
  // ("Alpha" lists everyone on Alpha Team). Runs before the role and status
  // filters below, so all of them combine.
  final query = normalizeSearchQuery(state.searchQuery);

  if (query.isNotEmpty) {
    results = results.where((responder) {
      return responderMatchesSearch(
        responder,
        query,
        teamName: teamsById[responder.teamID]?.teamName ?? '',
      );
    });
  }

  // Role Filter
  if (state.selectedRole != null) {
    results = results.where(
      (responder) => responder.role == state.selectedRole,
    );
  }

  // Status Filter
  if (state.activeOnly != null) {
    results = results.where(
      (responder) => responder.isActive == state.activeOnly,
    );
  }

  final sorted = results.toList();

  switch (state.sortColumnIndex) {
    case 0:
      sorted.sort(
        (a, b) => a.codeOrBadge.compareTo(b.codeOrBadge),
      );
      break;

    case 1:
      sorted.sort(
        (a, b) => a.fullName.compareTo(b.fullName),
      );
      break;

    case 2:
      sorted.sort(
        (a, b) => a.role.displayName.compareTo(b.role.displayName),
      );
      break;

    case 3:
      sorted.sort((a, b) {
        if (a.isActive == b.isActive) return 0;
        return a.isActive ? -1 : 1;
      });
      break;

    case 4:
      sorted.sort(
        (a, b) => a.availability.sortRank.compareTo(b.availability.sortRank),
      );
      break;
  }

  if (!state.sortAscending) {
    return sorted.reversed.toList();
  }

  return sorted;
});