import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_location_model.dart';
import '/repositories/responder_location_repository.dart';
import '/repositories/rtdb_responder_location_repository.dart';

final responderLocationRepositoryProvider =
    Provider<ResponderLocationRepository>((ref) {
  return RtdbResponderLocationRepository();
});

/// Which responder to follow for which report. A record, so two lookups with
/// the same IDs share one listener.
typedef ResponderTrackingKey = ({String reportID, String responderID});

/// Live position of the responder this station assigned to a report, read
/// from `responderLocations/{reportID}/{responderID}` (see
/// ResponderLocationRepository.watchLocation).
///
/// autoDispose on purpose: the Realtime Database listener exists only while
/// something is watching it (the selected, dispatched report), and is removed
/// as soon as the selection changes, so the app never listens to every
/// responder at once.
///
/// Data is null while there is no position yet; errors (for example denied
/// by the database rules) surface as AsyncError.
final responderLocationProvider = StreamProvider.autoDispose
    .family<ResponderLocationModel?, ResponderTrackingKey>((ref, key) {
  return ref.watch(responderLocationRepositoryProvider).watchLocation(
        key.reportID,
        responderID: key.responderID,
      );
});