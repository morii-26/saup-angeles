import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/repositories/firestore_responder_repository.dart';
import '/repositories/responder_repository.dart';

final responderRepositoryProvider = Provider<ResponderRepository>((ref) {
  return FirestoreResponderRepository();
});

/// Live profile of one responder, by `responders/{id}` document ID (a
/// report's `assignedTo`).
///
/// autoDispose: the Firestore listener lives only while the tracking dialog
/// (or whatever else is watching) is open.
final responderByIdProvider =
    StreamProvider.autoDispose.family<ResponderModel?, String>(
  (ref, responderID) {
    if (responderID.isEmpty) return Stream.value(null);

    return ref.watch(responderRepositoryProvider).watchResponder(responderID);
  },
);
