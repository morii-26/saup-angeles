import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/providers/responder_assignment_provider.dart';
import '/providers/team_provider.dart';
import '/utils/responder_search.dart';

// Named "Available" to stay distinct from filteredRespondersProvider
// (the Responder Accounts table).
//
// Search matches name, responder code, id and TEAM NAME, so typing a team's
// name lists the free responders on that team. Team names come from the
// teams stream the dispatcher dashboard already keeps open.
final filteredAvailableRespondersProvider =
    Provider<List<ResponderModel>>((ref) {
  final state = ref.watch(responderAssignmentProvider);
  final teamsById = ref.watch(teamsByIdProvider);
  final query = normalizeSearchQuery(state.searchQuery);

  if (query.isEmpty) {
    return state.responders;
  }

  return state.responders.where((responder) {
    return responder.fullName.toLowerCase().contains(query) ||
        responder.responderCode.toLowerCase().contains(query) ||
        responder.id.toLowerCase().contains(query) ||
        (teamsById[responder.teamID]?.teamName ?? '')
            .toLowerCase()
            .contains(query);
  }).toList();
});
