import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '/models/admin/emergency_service_model.dart';
import '/models/report_model.dart';
import '/models/response_model.dart';
import 'global_report_repository.dart';

class FirestoreGlobalReportRepository implements GlobalReportRepository {
  final FirebaseFirestore _firestore;

  FirestoreGlobalReportRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  @override
  Stream<List<ReportModel>> watchAllReports() {
    late final StreamController<List<ReportModel>> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? reportsSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? responsesSub;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? servicesSub;

    QuerySnapshot<Map<String, dynamic>>? reportsSnap;
    QuerySnapshot<Map<String, dynamic>>? responsesSnap;
    var stationNames = <String, String>{};
    var servicesLoaded = false;

    void emit() {
      final reportDocs = reportsSnap;
      final responseDocs = responsesSnap;

      if (reportDocs == null || responseDocs == null || !servicesLoaded) return;
      if (controller.isClosed) return;

      final byReport = <String, List<ResponseModel>>{};

      for (final doc in responseDocs.docs) {
        final response = ResponseModel.tryFromMap(doc.id, doc.data());
        if (response == null) continue;

        (byReport[response.reportID] ??= []).add(response);
      }

      final reports = <ReportModel>[];

      for (final doc in reportDocs.docs) {
        // ReportModel.fromMap hard-casts createdAt and location. One
        // malformed document must not blank the whole table, so skip it.
        try {
          reports.add(
            ReportModel.fromMap(doc.data(), doc.id).withResponses(
              byReport[doc.id] ?? const [],
              stationNames: stationNames,
            ),
          );
        } catch (e) {
          debugPrint('[GLOBAL REPORTS] skipping ${doc.id}: $e');
        }
      }

      controller.add(reports);
    }

    controller = StreamController<List<ReportModel>>(
      onListen: () {
        reportsSub = _firestore.collection('reports').snapshots().listen(
          (snapshot) {
            reportsSnap = snapshot;
            emit();
          },
          onError: controller.addError,
        );

        // A Super Admin may read every response, so no serviceID filter.
        responsesSub = _firestore.collection('responses').snapshots().listen(
          (snapshot) {
            responsesSnap = snapshot;
            emit();
          },
          onError: controller.addError,
        );

        // Station names for the Agency column; losing them only costs labels.
        servicesSub = _firestore.collection('emergencyServices').snapshots().listen(
          (snapshot) {
            stationNames = {
              for (final doc in snapshot.docs)
                if (EmergencyServiceModel.tryFromMap(doc.data(), doc.id)
                    case final station?)
                  doc.id: station.name,
            };
            servicesLoaded = true;
            emit();
          },
          onError: (Object error) {
            debugPrint('[GLOBAL REPORTS] Could not read station names: $error');
            servicesLoaded = true;
            emit();
          },
        );
      },
      onCancel: () async {
        await reportsSub?.cancel();
        await responsesSub?.cancel();
        await servicesSub?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Future<void> rerouteResponse({
    required ReportModel report,
    required ResponseModel response,
    required EmergencyServiceModel station,
  }) async {
    if (!station.isActive) {
      throw ArgumentError('${station.id} is not an active station.');
    }

    if (station.type != response.serviceType) {
      throw ArgumentError(
        '${station.id} is a ${station.type.name} station, but this response '
        'is for ${response.serviceType.name}.',
      );
    }

    final stationLocation = station.location;
    final incident = report.location;

    final distance = stationLocation == null
        ? null
        : Geolocator.distanceBetween(
            stationLocation.latitude,
            stationLocation.longitude,
            incident.latitude,
            incident.longitude,
          );

    // Only keys the Super Admin is allowed to write on each document.
    final routing = <String, Object?>{
      'serviceID': station.id,
      'routingStatus': ResponseModel.routedStatus,
      if (distance != null) 'serviceDistanceMeters': distance,
    };

    final batch = _firestore.batch()
      ..update(_firestore.collection('responses').doc(response.responseID), routing);

    // reports.serviceID holds the PRIMARY station only.
    if (response.isPrimary) {
      batch.update(_firestore.collection('reports').doc(response.reportID), routing);
    }

    await batch.commit();
  }
}
