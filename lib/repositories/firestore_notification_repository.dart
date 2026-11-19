import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/notification_alert_model.dart';
import '/models/report_model.dart';
import '/models/response_model.dart';
import 'notification_repository.dart';

class FirestoreNotificationRepository implements NotificationRepository {
  FirestoreNotificationRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const _reportsCollection = 'reports';
  static const _responsesCollection = 'responses';

  @override
  Stream<ReportNotificationEvent> watchReportEvents(
    EmergencyType department,
    String serviceID,
  ) {
    if (serviceID.isEmpty) return const Stream<ReportNotificationEvent>.empty();

    // The station's responses. The serviceID filter is required by
    // firestore.rules, and it also covers secondary services, which a query on
    // reports.incidentType would miss.
    final query = _firestore
        .collection(_responsesCollection)
        .where('serviceID', isEqualTo: serviceID);

    late final StreamController<ReportNotificationEvent> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subscription;

    // Tracks the last-seen status per report so a `modified` doc change can
    // be compared against what it used to be. Seeded (without emitting
    // anything) from the very first snapshot, so pre-existing responses don't
    // fire a flood of events the moment a dispatcher opens the dashboard.
    final lastKnownStatus = <String, ReportStatus>{};
    var caughtUp = false;

    // Each event needs the incident's details, read once from the report.
    // Chained so events still come out in the order they happened.
    var pending = Future<void>.value();

    void emit(NotificationEventType type, ResponseModel response) {
      pending = pending.then((_) async {
        if (controller.isClosed) return;

        try {
          final doc = await _firestore
              .collection(_reportsCollection)
              .doc(response.reportID)
              .get();
          final data = doc.data();

          if (!doc.exists || data == null) return;

          controller.add(
            ReportNotificationEvent(
              type: type,
              report: ReportModel.fromMap(data, doc.id).asSeenBy(response),
            ),
          );
        } catch (e) {
          debugPrint('[NOTIFICATIONS] Could not read report '
              '${response.reportID} for a ${type.name} event: $e');
        }
      });
    }

    controller = StreamController<ReportNotificationEvent>(
      onListen: () {
        subscription = query.snapshots().listen(
          (snapshot) {
            for (final change in snapshot.docChanges) {
              final data = change.doc.data();
              if (data == null) continue;

              final response = ResponseModel.tryFromMap(change.doc.id, data);
              if (response == null) continue;

              if (!caughtUp) {
                lastKnownStatus[response.reportID] = response.status;
                continue;
              }

              if (change.type == DocumentChangeType.added) {
                lastKnownStatus[response.reportID] = response.status;
                emit(NotificationEventType.newReport, response);
                continue;
              }

              if (change.type == DocumentChangeType.modified) {
                final previousStatus = lastKnownStatus[response.reportID];
                lastKnownStatus[response.reportID] = response.status;

                if (previousStatus == response.status) continue;

                final eventType = _eventTypeForStatus(response.status);
                if (eventType != null) emit(eventType, response);
              }

              // DocumentChangeType.removed is intentionally ignored: we
              // only surface events for responses being actively worked.
            }

            caughtUp = true;
          },
          onError: controller.addError,
        );
      },
      onCancel: () async {
        await subscription?.cancel();
      },
    );

    return controller.stream;
  }

  static NotificationEventType? _eventTypeForStatus(ReportStatus status) {
    switch (status) {
      case ReportStatus.dispatched:
        return NotificationEventType.dispatched;
      case ReportStatus.onScene:
        return NotificationEventType.onScene;
      case ReportStatus.resolved:
        return NotificationEventType.resolved;
      case ReportStatus.pending:
      case ReportStatus.accepted:
      case ReportStatus.held:
        return null;
    }
  }
}
