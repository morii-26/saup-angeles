import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/repositories/firestore_team_repository.dart';
import '/repositories/team_repository.dart';
import 'auth_provider.dart';

final teamRepositoryProvider = Provider<TeamRepository?>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) return null;

  return FirestoreTeamRepository(
    department: dispatcher.department,
    agencyId: dispatcher.assignedAgencyID,
  );
});
