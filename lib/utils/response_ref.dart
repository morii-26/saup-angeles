import 'package:cloud_firestore/cloud_firestore.dart';

import '/enum/emergency_type.dart';
import '/models/response_model.dart';

/// Reads one document. Pass `transaction.get` to read inside a transaction.
typedef ResponseReader = Future<DocumentSnapshot<Map<String, dynamic>>> Function(
  DocumentReference<Map<String, dynamic>> ref,
);

/// The response document of the station [serviceID] on [reportId].
///
/// The first station of a service on an incident has the plain
/// `{reportID}_{type}` id. A further station of the SAME service (a
/// same-department forward) has `{reportID}_{type}_{serviceID}`. A dispatcher
/// can read only their own station's responses (firestore.rules), so the
/// station-specific id is tried first (reading a missing document is allowed)
/// and the plain id is the fallback; the plain document is never read when it
/// belongs to another station.
///
/// Falls back to the plain id when [serviceID] is empty (dispatchers created
/// before stations existed).
Future<DocumentReference<Map<String, dynamic>>> resolveStationResponseRef({
  required CollectionReference<Map<String, dynamic>> responses,
  required String reportId,
  required EmergencyType department,
  required String serviceID,
  ResponseReader? read,
}) async {
  final plain = responses.doc(ResponseModel.idFor(reportId, department));

  if (serviceID.isEmpty) return plain;

  final forwarded = responses.doc(
    ResponseModel.idForStation(reportId, department, serviceID),
  );
  final snapshot = await (read ?? (ref) => ref.get())(forwarded);

  return snapshot.exists ? forwarded : plain;
}
