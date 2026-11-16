import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/auth_provider.dart';
import '/repositories/firestore_responder_assignment_repository.dart';
import '/repositories/responder_assignment_repository.dart';

// Nullable, never throws: returns null when there is no signed-in dispatcher
// so it can't poison ResponderAssignmentViewModel.build().
final responderAssignmentRepositoryProvider =
    Provider<ResponderAssignmentRepository?>((ref) {
  final dispatcher = ref.watch(currentDispatcherProvider);

  if (dispatcher == null) {
    return null;
  }

  return FirestoreResponderAssignmentRepository(
    department: dispatcher.department,
    agencyId: dispatcher.assignedAgencyID,
    dispatcherId: dispatcher.uid,
    dispatcherName: dispatcher.fullName,
  );
});