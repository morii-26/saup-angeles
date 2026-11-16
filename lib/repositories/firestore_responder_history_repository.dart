import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '/models/dispatched_report_entry.dart';
import '/models/response_model.dart';
import '/utils/responder_history_filter.dart';
import 'responder_history_repository.dart';

/// Reads a responder's history from the incident/response split:
///
///  * `responses` (where assignedTo / assignedPartnerID == the responder AND
///    serviceID == this station) says who was sent, when, and how it ended;
///  * `reports/{reportID}` adds the reference number and text for each row.
///
/// The `serviceID` equality filter is not optional: firestore.rules only let
/// a dispatcher read a response when the query itself proves it belongs to
/// their station. It also keeps another station's data out of the history.
///
/// Both filters are equalities, so no composite index is needed (sorting and
/// date filtering happen in memory).
class FirestoreResponderHistoryRepository implements ResponderHistoryRepository {
  final String serviceID;
  final FirebaseFirestore _firestore;

  FirestoreResponderHistoryRepository({
    required this.serviceID,
    FirebaseFirestore? firestore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance;

  /// How many report documents are fetched at once.
  static const _batchSize = 10;

  @override
  Future<List<DispatchedReportEntry>> fetchDispatchedReports({
    required String responderId,
    bool isPartner = false,
  }) async {
    // A dispatcher with no station can't read any response (and the query
    // would be denied), so say so instead of throwing a permission error.
    if (serviceID.isEmpty || responderId.isEmpty) return const [];

    final snapshot = await _firestore
        .collection('responses')
        .where(
          isPartner ? ResponseModel.partnerIdField : ResponseModel.responderIdField,
          isEqualTo: responderId,
        )
        .where('serviceID', isEqualTo: serviceID)
        .get();

    final responses = <ResponseModel>[];

    for (final doc in snapshot.docs) {
      final response = ResponseModel.tryFromMap(doc.id, doc.data());
      if (response != null) responses.add(response);
    }

    final reports = await _loadReports({for (final r in responses) r.reportID});

    return sortDispatchedNewestFirst(
      responses.map(
        (response) => DispatchedReportEntry.fromResponse(
          response,
          report: reports[response.reportID],
          wasPartner: isPartner,
        ),
      ),
    );
  }

  /// Raw report documents by id. A report that can't be read (or is gone)
  /// is simply missing from the map: its history row still shows, without the
  /// reference number and text, instead of failing the whole list.
  Future<Map<String, Map<String, dynamic>>> _loadReports(
    Set<String> reportIds,
  ) async {
    final result = <String, Map<String, dynamic>>{};
    final ids = reportIds.toList();

    for (var i = 0; i < ids.length; i += _batchSize) {
      final batch = ids.sublist(i, (i + _batchSize).clamp(0, ids.length));

      await Future.wait(batch.map((id) async {
        try {
          final doc = await _firestore.collection('reports').doc(id).get();
          final data = doc.data();
          if (data != null) result[id] = data;
        } catch (e) {
          debugPrint('[RESPONDER HISTORY] Could not read report $id: $e');
        }
      }));
    }

    return result;
  }
}
