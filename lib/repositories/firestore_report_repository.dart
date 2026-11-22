import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

import '/models/forward_report_result.dart';
import '/utils/response_ref.dart';
import '/models/prank_flag_result.dart';
import '/models/report_model.dart';
import '/models/response_model.dart';
import 'report_repository.dart';
import 'responder_assignment_repository.dart'
    show ResponderUnavailableException;
import '/enum/emergency_type.dart';
import '/enum/fire_type.dart';
import '/enum/report_status.dart';
import '/enum/report_priority.dart';
import '/enum/report_type.dart';

class FirestoreReportRepository implements ReportRepository {
  final FirebaseFirestore _firestore;
  final EmergencyType department;

  /// The dispatcher's station (emergencyServices doc ID). The queue is every
  /// response routed to it; '' (a dispatcher with no station) sees nothing.
  final String serviceID;

  /// Display name of that station (the dispatcher's assignedAgencyName), put
  /// on each report as its agency name now that the report carries none.
  final String serviceName;
  final FirebaseFunctions? _functionsOverride;

  FirestoreReportRepository({
    required this.department,
    required this.serviceID,
    this.serviceName = '',
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _functionsOverride = functions;

  // Resolved lazily so constructing the repository (and the tests that do)
  // never touches FirebaseFunctions.
  FirebaseFunctions get _functions =>
      _functionsOverride ?? FirebaseFunctions.instance;

  CollectionReference<Map<String, dynamic>> get _reportsCollection =>
      _firestore.collection('reports');

  CollectionReference<Map<String, dynamic>> get _responsesCollection =>
      _firestore.collection('responses');

  /// The station's responses, keyed by reportID. The serviceID filter is
  /// required by firestore.rules (it is how the query is proven readable).
  Query<Map<String, dynamic>> get _stationResponses =>
      _responsesCollection.where('serviceID', isEqualTo: serviceID);

  /// This station's response on [reportId]: `{reportID}_{type}`, or
  /// `{reportID}_{type}_{serviceID}` when the station was forwarded to by
  /// another station of its own department (see resolveStationResponseRef).
  Future<DocumentReference<Map<String, dynamic>>> _ownResponseRef(
    String reportId, {
    ResponseReader? read,
  }) =>
      resolveStationResponseRef(
        responses: _responsesCollection,
        reportId: reportId,
        department: department,
        serviceID: serviceID,
        read: read,
      );

  /// The station's responders, to look names up by a response's `assignedTo`
  /// (responses don't store a name). Equality filter on the dual-written
  /// assignedAgencyID so it works before and after the serviceID backfill.
  Query<Map<String, dynamic>> get _stationResponders => _firestore
      .collection('responders')
      .where('assignedAgencyID', isEqualTo: serviceID);

  Map<String, String> _parseNames(QuerySnapshot<Map<String, dynamic>> snapshot) {
    final names = <String, String>{};

    for (final doc in snapshot.docs) {
      final name = (doc.data()['fullName'] as String?)?.trim() ?? '';
      if (name.isNotEmpty) names[doc.id] = name;
    }

    return names;
  }

  /// Never fails the queue: without names, rows fall back to the responder id.
  Future<Map<String, String>> _loadNames() async {
    try {
      return _parseNames(await _stationResponders.get());
    } catch (e) {
      debugPrint('[REPORTS] Could not load responder names: $e');
      return const {};
    }
  }

  /// The report as the station sees it, with the assignee's name filled in.
  ReportModel _seenBy(
    ReportModel report,
    ResponseModel response,
    Map<String, String> names,
  ) {
    var seen = report.asSeenBy(response);

    if (serviceName.isNotEmpty) {
      seen = seen.copyWith(assignedAgencyName: serviceName);
    }

    // The name stored on the response wins; look one up only for responses
    // that predate it.
    final name = names[response.assignedTo];

    return response.assignedResponderName.isNotEmpty || name == null
        ? seen
        : seen.copyWith(assignedResponderName: name);
  }

  Map<String, ResponseModel> _parseResponses(
    QuerySnapshot<Map<String, dynamic>> snapshot,
  ) {
    final byReport = <String, ResponseModel>{};

    for (final doc in snapshot.docs) {
      final response = ResponseModel.tryFromMap(doc.id, doc.data());

      if (response == null) {
        debugPrint('[REPORTS] Skipping response ${doc.id}: unknown serviceType');
        continue;
      }

      byReport[response.reportID] = response;
    }

    return byReport;
  }

  @override
  Future<List<ReportModel>> getReports() async {
    if (serviceID.isEmpty) {
      debugPrint('[REPORTS] Dispatcher has no station (serviceID); queue is empty.');
      return const [];
    }

    final responses = _parseResponses(await _stationResponses.get());
    final names = await _loadNames();

    // One read per report, in parallel. (A whereIn query can't be used: the
    // rules only allow reading a report by ID through a station's response.)
    final reports = await Future.wait(
      responses.values.map((response) async {
        final doc = await _reportsCollection.doc(response.reportID).get();

        if (!doc.exists || doc.data() == null) return null;

        return _seenBy(ReportModel.fromMap(doc.data()!, doc.id), response, names);
      }),
    );

    return reports.whereType<ReportModel>().toList();
  }

  @override
  Stream<List<ReportModel>> watchReports() {
    if (serviceID.isEmpty) {
      debugPrint('[REPORTS] Dispatcher has no station (serviceID); queue is empty.');
      return Stream.value(const <ReportModel>[]);
    }

    debugPrint('[REPORTS] Watching responses for station: $serviceID');

    late final StreamController<List<ReportModel>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? responsesSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? namesSub;

    var names = <String, String>{};
    var namesLoaded = false;

    final responses = <String, ResponseModel>{};
    final reports = <String, ReportModel>{};
    final reportSubs = <String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>{};
    // Reports whose first snapshot has arrived (found or not).
    final loaded = <String>{};

    void emit() {
      if (controller.isClosed) return;

      // Wait until every response's report has loaded once, so the table
      // never flashes a partial list.
      if (!namesLoaded || !responses.keys.every(loaded.contains)) return;

      controller.add([
        for (final response in responses.values)
          if (reports[response.reportID] case final report?)
            _seenBy(report, response, names),
      ]);
    }

    Future<void> dropReportListeners(Iterable<String> ids) async {
      for (final id in ids.toList()) {
        await reportSubs.remove(id)?.cancel();
        reports.remove(id);
        loaded.remove(id);
      }
    }

    controller = StreamController<List<ReportModel>>(
      onListen: () {
        // Responder names, live. A failure only costs the names.
        namesSub = _stationResponders.snapshots().listen(
          (snapshot) {
            names = _parseNames(snapshot);
            namesLoaded = true;
            emit();
          },
          onError: (Object error) {
            debugPrint('[REPORTS] Could not watch responder names: $error');
            namesLoaded = true;
            emit();
          },
        );

        responsesSub = _stationResponses.snapshots().listen(
          (snapshot) {
            responses
              ..clear()
              ..addAll(_parseResponses(snapshot));

            unawaited(dropReportListeners(
              reportSubs.keys.where((id) => !responses.containsKey(id)),
            ));

            for (final id in responses.keys) {
              if (reportSubs.containsKey(id)) continue;

              reportSubs[id] = _reportsCollection.doc(id).snapshots().listen(
                (doc) {
                  if (doc.exists && doc.data() != null) {
                    reports[id] = ReportModel.fromMap(doc.data()!, doc.id);
                  } else {
                    reports.remove(id);
                  }
                  loaded.add(id);
                  emit();
                },
                onError: controller.addError,
              );
            }

            emit();
          },
          onError: controller.addError,
        );
      },
      onCancel: () async {
        await responsesSub?.cancel();
        await namesSub?.cancel();
        await dropReportListeners(reportSubs.keys);
      },
    );

    return controller.stream;
  }

  @override
  Future<ReportModel?> getReportById(String reportId) async {
    final doc = await _reportsCollection.doc(reportId).get();

    if (!doc.exists || doc.data() == null) {
      return null;
    }

    final report = ReportModel.fromMap(doc.data()!, doc.id);

    // The response id is deterministic (see resolveStationResponseRef), so
    // no query is needed.
    final responseDoc = await (await _ownResponseRef(reportId)).get();

    if (responseDoc.exists && responseDoc.data() != null) {
      final response = ResponseModel.tryFromMap(responseDoc.id, responseDoc.data()!);

      if (response != null && response.serviceID == serviceID) {
        var names = const <String, String>{};

        if (response.hasResponder && response.assignedResponderName.isEmpty) {
          try {
            final responder = await _firestore
                .collection('responders')
                .doc(response.assignedTo)
                .get();
            final name = (responder.data()?['fullName'] as String?)?.trim() ?? '';
            if (name.isNotEmpty) names = {response.assignedTo: name};
          } catch (e) {
            debugPrint('[REPORTS] Could not load responder name: $e');
          }
        }

        return _seenBy(report, response, names);
      }
    }

    return report;
  }

  @override
  Future<void> updateReport(ReportModel report) async {
    await _reportsCollection.doc(report.reportID).update(report.toMap());
  }

  @override
  Future<bool> acceptReport(String reportId) {
    // This station's response, not the report: a report's status is derived
    // by a Cloud Function and clients can't write it.
    return _ownResponseRef(reportId).then((docRef) => _acceptResponse(docRef, reportId));
  }

  Future<bool> _acceptResponse(
    DocumentReference<Map<String, dynamic>> docRef,
    String reportId,
  ) {
    // Transaction: only write if the response is still pending, so two
    // dispatchers can't both "win". Writes just status and acceptedAt.
    return _firestore.runTransaction<bool>((transaction) async {
      final snapshot = await transaction.get(docRef);

      if (!snapshot.exists) {
        throw StateError('Response for report $reportId no longer exists.');
      }

      final status = snapshot.data()?['status'] as String?;

      // A missing status is treated as pending.
      if (status != null && status != ReportStatus.pending.name) {
        return false;
      }

      transaction.update(docRef, {
        'status': ReportStatus.accepted.name,
        'acceptedAt': FieldValue.serverTimestamp(),
      });
      return true;
    });
  }

  /// Frees [responder] if (and only if) it is still locked to [reportId], so a
  /// responder sent somewhere else in the meantime is never unlocked.
  void _releaseResponderIfLockedTo(
    Transaction transaction,
    DocumentSnapshot<Map<String, dynamic>>? responder,
    String reportId,
  ) {
    final data = responder?.data();

    if (responder == null || !responder.exists || data == null) return;
    if (data['currentReportID'] != reportId) return;

    transaction.update(responder.reference, {
      'isAvailable': true,
      'currentReportID': FieldValue.delete(),
    });
  }

  /// Reads this station's response inside [transaction] and checks it is
  /// routed to this station. Throws StateError otherwise.
  Future<(DocumentReference<Map<String, dynamic>>, Map<String, dynamic>)>
      _readOwnResponse(Transaction transaction, String reportId) async {
    final ref = await _ownResponseRef(reportId, read: transaction.get);
    final snapshot = await transaction.get(ref);
    final data = snapshot.data();

    if (!snapshot.exists || data == null) {
      throw StateError('Response for report $reportId no longer exists.');
    }

    if (serviceID.isEmpty || data['serviceID'] != serviceID) {
      throw StateError('Report $reportId is routed to another station.');
    }

    return (ref, data);
  }

  /// Clears the assignee: the responder's id (`assignedTo`) and name, and the
  /// buddy-system partner paired with them.
  Map<String, Object?> _clearAssignee() => {
        ResponseModel.responderIdField: FieldValue.delete(),
        ResponseModel.responderNameField: FieldValue.delete(),
        ResponseModel.partnerIdField: FieldValue.delete(),
        ResponseModel.partnerNameField: FieldValue.delete(),
      };

  /// Reads the partner paired on [data] (null when solo). Call before any
  /// write in the transaction.
  Future<DocumentSnapshot<Map<String, dynamic>>?> _readPartner(
    Transaction transaction,
    Map<String, dynamic> data,
  ) async {
    final partnerId = ResponseModel.partnerOf(data);

    return partnerId.isEmpty
        ? null
        : transaction.get(_firestore.collection('responders').doc(partnerId));
  }

  @override
  Future<bool> closeResponseWithoutDispatch(String reportId) {
    return _firestore.runTransaction<bool>((transaction) async {
      final (ref, data) = await _readOwnResponse(transaction, reportId);

      final status = data['status'] as String?;

      // Only before the responder app has taken over (a missing status counts
      // as pending).
      if (status != null &&
          status != ReportStatus.pending.name &&
          status != ReportStatus.accepted.name) {
        return false;
      }

      final assignedTo = ResponseModel.assigneeOf(data);
      final responder = assignedTo.isEmpty
          ? null
          : await transaction.get(_firestore.collection('responders').doc(assignedTo));
      final partner = await _readPartner(transaction, data);

      _releaseResponderIfLockedTo(transaction, responder, reportId);
      _releaseResponderIfLockedTo(transaction, partner, reportId);

      transaction.update(ref, {
        'status': ReportStatus.resolved.name,
        'resolvedAt': FieldValue.serverTimestamp(),
        if (assignedTo.isNotEmpty) ..._clearAssignee(),
      });
      return true;
    });
  }

  @override
  Future<bool> reopenResponse(String reportId) {
    return _firestore.runTransaction<bool>((transaction) async {
      final (ref, data) = await _readOwnResponse(transaction, reportId);

      if (data['status'] != ReportStatus.resolved.name) return false;

      final assignedTo = ResponseModel.assigneeOf(data);
      final responder = assignedTo.isEmpty
          ? null
          : await transaction.get(_firestore.collection('responders').doc(assignedTo));
      final partner = await _readPartner(transaction, data);

      _releaseResponderIfLockedTo(transaction, responder, reportId);
      _releaseResponderIfLockedTo(transaction, partner, reportId);

      // Only keys a dispatcher may write on a response (firestore.rules).
      transaction.update(ref, {
        'status': ReportStatus.pending.name,
        ..._clearAssignee(),
        'acceptedAt': FieldValue.delete(),
        'dispatchedAt': FieldValue.delete(),
        'arrivedAt': FieldValue.delete(),
        'resolvedAt': FieldValue.delete(),
        'etaSeconds': FieldValue.delete(),
        'etaDistanceMeters': FieldValue.delete(),
      });
      return true;
    });
  }

  @override
  Future<bool> holdResponse(String reportId) {
    return _firestore.runTransaction<bool>((transaction) async {
      final (ref, data) = await _readOwnResponse(transaction, reportId);

      final status = data['status'] as String?;

      // Only a response that has a responder working it (assigned or en
      // route) is parked; once on scene the responder owns the case.
      if (status != ReportStatus.accepted.name &&
          status != ReportStatus.dispatched.name) {
        return false;
      }

      final assignedTo = ResponseModel.assigneeOf(data);
      final isTeam = ResponseModel.teamOf(data).isNotEmpty;

      // A team's members are locked and freed by the Cloud Functions, so only
      // a single responder (and partner) is released here.
      final responder = assignedTo.isEmpty || isTeam
          ? null
          : await transaction.get(_firestore.collection('responders').doc(assignedTo));
      final partner = isTeam ? null : await _readPartner(transaction, data);

      _releaseResponderIfLockedTo(transaction, responder, reportId);
      _releaseResponderIfLockedTo(transaction, partner, reportId);

      // Only keys a dispatcher may write on a response (firestore.rules). The
      // assignee stays so the case still shows on their app as "On Hold"; the
      // partner officer is released and has to be paired again on resume.
      transaction.update(ref, {
        'status': ReportStatus.held.name,
        'statusBeforeHold': status,
        'heldAt': FieldValue.serverTimestamp(),
        ResponseModel.partnerIdField: FieldValue.delete(),
        ResponseModel.partnerNameField: FieldValue.delete(),
      });
      return true;
    });
  }

  @override
  Future<bool> resumeResponse(String reportId) {
    return _firestore.runTransaction<bool>((transaction) async {
      final (ref, data) = await _readOwnResponse(transaction, reportId);

      if (data['status'] != ReportStatus.held.name) return false;

      final assignedTo = ResponseModel.assigneeOf(data);
      final isTeam = ResponseModel.teamOf(data).isNotEmpty;

      final responder = assignedTo.isEmpty || isTeam
          ? null
          : await transaction.get(_firestore.collection('responders').doc(assignedTo));
      final responderData = responder?.data();

      // The responder may only be taken back while they are free, or locked
      // to this very report. A lock left behind by a report that has since
      // been resolved does not count as busy.
      if (responder != null && responder.exists && responderData != null) {
        final lockedTo = (responderData['currentReportID'] as String?)?.trim() ?? '';

        var busy = responderData['isAvailable'] == false &&
            lockedTo.isNotEmpty &&
            lockedTo != reportId;

        if (busy) {
          final otherRef = await _ownResponseRef(lockedTo, read: transaction.get);
          final other = await transaction.get(otherRef);

          busy = other.exists && other.data()?['status'] != ReportStatus.resolved.name;
        }

        if (busy) {
          throw const ResponderUnavailableException(
            'That responder is still busy on another report. Resume this '
            'one once they are free.',
          );
        }

        transaction.update(responder.reference, {
          'isAvailable': false,
          'currentReportID': reportId,
        });
      }

      final before = data['statusBeforeHold'] as String?;
      final restored = before == ReportStatus.dispatched.name
          ? ReportStatus.dispatched
          : ReportStatus.accepted;

      transaction.update(ref, {
        'status': restored.name,
        'statusBeforeHold': FieldValue.delete(),
        'heldAt': FieldValue.delete(),
      });
      return true;
    });
  }

  @override
  Future<bool> confirmCancelRequest(String reportId) {
    return _firestore.runTransaction<bool>((transaction) async {
      final (ref, data) = await _readOwnResponse(transaction, reportId);

      final status = data['status'] as String?;

      if (data['cancelRequestedAt'] == null ||
          status == ReportStatus.resolved.name ||
          status == ReportStatus.cancelled.name) {
        return false;
      }

      final assignedTo = ResponseModel.assigneeOf(data);
      final isTeam = ResponseModel.teamOf(data).isNotEmpty;

      // Same release rule as holdResponse: a team is freed by the Cloud
      // Functions; a single responder (and partner) is freed here.
      final responder = assignedTo.isEmpty || isTeam
          ? null
          : await transaction.get(_firestore.collection('responders').doc(assignedTo));
      final partner = isTeam ? null : await _readPartner(transaction, data);

      _releaseResponderIfLockedTo(transaction, responder, reportId);
      _releaseResponderIfLockedTo(transaction, partner, reportId);

      transaction.update(ref, {
        'status': ReportStatus.cancelled.name,
        'cancelledBy': 'dispatcher',
        'cancelledAt': FieldValue.serverTimestamp(),
        // Only a held response carries these (see firestore.rules).
        if (status == ReportStatus.held.name) ...{
          'heldAt': FieldValue.delete(),
          'statusBeforeHold': FieldValue.delete(),
        },
      });
      return true;
    });
  }

  @override
  Future<bool> declineCancelRequest(String reportId) {
    return _firestore.runTransaction<bool>((transaction) async {
      final (ref, data) = await _readOwnResponse(transaction, reportId);

      if (data['cancelRequestedAt'] == null) return false;

      // The onCancelRequestDeclined Cloud Function then clears the report's
      // own cancelRequestedAt mirror.
      transaction.update(ref, {'cancelRequestedAt': FieldValue.delete()});
      return true;
    });
  }

  @override
  Future<void> updateReportPriority(
    String reportId,
    ReportPriorityEnum priority,
  ) async {
    await _reportsCollection.doc(reportId).update({
      'priority': priority.name,
    });
  }

  @override
  Future<void> updateReportFireType(
    String reportId,
    FireTypeEnum fireType,
  ) async {
    await _reportsCollection.doc(reportId).update({
      'fireType': fireType.name,
    });
  }

  @override
  Future<String> createReport(ReportModel report) async {
    final docRef = _reportsCollection.doc();

    final withId = report.copyWith(reportID: docRef.id);

    // SMS and walk-in reports are written in their agreed schemas (see
    // toSmsMap / toWalkInMap).
    final data = (switch (withId.reportType) {
      ReportType.sms => withId.toSmsMap(),
      ReportType.walkIn => withId.toWalkInMap(),
      _ => withId.toMap(),
    })
      ..['createdAt'] = FieldValue.serverTimestamp();

    await docRef.set(data);

    return docRef.id;
  }

  @override
  Future<PrankFlagResult> setReportPrankFlag(
    String reportId, {
    required bool isPrank,
    String? reason,
  }) async {
    // FirebaseFunctionsException is deliberately not wrapped: the View
    // switches on its `.code` (permission-denied, not-found, ...).
    final result = await _functions.httpsCallable('setReportPrankFlag').call({
      'reportId': reportId,
      'isPrank': isPrank,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });

    return PrankFlagResult.fromMap(Map<String, dynamic>.from(result.data as Map));
  }

  @override
  Future<List<ForwardReportResult>> forwardReport({
    required String reportId,
    required List<ForwardTarget> targets,
  }) async {
    // FirebaseFunctionsException is deliberately not wrapped: the dialog
    // switches on its `.code`.
    final result = await _functions.httpsCallable('forwardReport').call({
      'reportId': reportId,
      'targets': [for (final t in targets) t.toMap()],
    });

    return ForwardReportResult.listFromMap(
      Map<String, dynamic>.from(result.data as Map),
    );
  }

  @override
  Future<bool?> waitForResponse(
    String reportId,
    EmergencyType service, {
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final snapshot = await _responsesCollection
          .doc('${reportId}_${service.name}')
          .snapshots()
          .firstWhere((s) => s.exists)
          .timeout(timeout);

      return snapshot.exists;
    } on TimeoutException {
      return false;
    } catch (e) {
      // Could not look (rules, network): unknown, not "missing".
      debugPrint('[REPORTS] Response check skipped: $e');

      return null;
    }
  }

  @override
  Future<bool> referenceNumberExists(String referenceNumber) async {
    final snapshot = await _reportsCollection
        .where('referenceNumber', isEqualTo: referenceNumber)
        .limit(1)
        .get();

    return snapshot.docs.isNotEmpty;
  }
}