import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/notification_alert_model.dart';
import '/models/report_model.dart';
import '/models/responder_attachment.dart';
import '/models/response_model.dart';
import '/utils/response_change_tracker.dart';
import 'notification_repository.dart';

class FirestoreNotificationRepository implements NotificationRepository {
  FirestoreNotificationRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const _reportsCollection = 'reports';
  static const _responsesCollection = 'responses';

  /// Longest note text shown in a notification.
  static const _notePreviewLength = 120;

  @override
  Stream<StationActivity> watchStationActivity(
    EmergencyType department,
    String serviceID,
  ) {
    if (serviceID.isEmpty) return const Stream<StationActivity>.empty();

    // The station's responses. The serviceID filter is required by
    // firestore.rules, and it also covers secondary services, which a query on
    // reports.incidentType would miss.
    final query = _firestore
        .collection(_responsesCollection)
        .where('serviceID', isEqualTo: serviceID);

    late final StreamController<StationActivity> controller;
    StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? subscription;

    // Compares each snapshot with the last one seen. Seeded (without
    // emitting anything) from the very first snapshot, so pre-existing
    // responses don't fire events or sounds the moment a dispatcher opens the
    // dashboard.
    final tracker = ResponseChangeTracker();
    var caughtUp = false;

    // `reports/{id}` listeners, one per response that is still being worked.
    // A closed (resolved or cancelled) response has none, so a report that is
    // done can never ring the update chime, however it is edited afterwards.
    final reportSubs =
        <String, StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>>{};
    final reportPrints = <String, String>{};
    final activeReports = <String>{};

    // Each event needs the incident's details, read once from the report.
    // Chained so events still come out in the order they happened.
    var pending = Future<void>.value();

    void emit(
      NotificationEventType type,
      ResponseModel response, {
      String detail = '',
      int itemCount = 1,
      String idKey = '',
      DateTime? occurredAt,
      bool fromLocalWrite = false,
    }) {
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
              detail: detail,
              itemCount: itemCount,
              idKey: idKey,
              occurredAt: occurredAt,
              fromLocalWrite: fromLocalWrite,
            ),
          );
        } catch (e) {
          debugPrint('[NOTIFICATIONS] Could not read report '
              '${response.reportID} for a ${type.name} event: $e');
        }
      });
    }

    Future<void> dropReportListener(String reportID) async {
      activeReports.remove(reportID);
      reportPrints.remove(reportID);
      await reportSubs.remove(reportID)?.cancel();
    }

    // Keeps exactly one `reports/{id}` listener per response that is not
    // closed. Its first snapshot only records the document's fingerprint.
    void syncReportListener(ResponseModel response) {
      final id = response.reportID;

      if (response.status.isClosed) {
        unawaited(dropReportListener(id));
        return;
      }

      activeReports.add(id);
      if (reportSubs.containsKey(id)) return;

      reportSubs[id] = _firestore
          .collection(_reportsCollection)
          .doc(id)
          .snapshots()
          .listen(
        (doc) {
          final data = doc.data();
          if (!doc.exists || data == null) return;

          final fingerprint = ResponseChangeTracker.reportFingerprint(data);
          final previous = reportPrints[id];
          reportPrints[id] = fingerprint;

          // First snapshot (initial load) and unchanged data (a metadata-only
          // snapshot, or a background write that rewrote the same values).
          if (previous == null || previous == fingerprint) return;
          // The dispatcher's own edit, not news to them.
          if (doc.metadata.hasPendingWrites) return;
          if (!activeReports.contains(id)) return;
          if (controller.isClosed) return;

          controller.add(ReportUpdateActivity(reportID: id));
        },
        onError: (Object e) =>
            debugPrint('[NOTIFICATIONS] Could not watch report $id: $e'),
      );
    }

    void handleModified(ResponseModel response, {required bool localWrite}) {
      final delta = tracker.apply(response, fromLocalWrite: localWrite);

      syncReportListener(response);

      if (delta.statusChanged) {
        final eventType = _eventTypeForStatus(response.status);

        if (eventType != null) {
          // The cancellation carries who cancelled and when; the other
          // lifecycle events take what they need from the report itself.
          final cancelled = eventType == NotificationEventType.cancelled;

          emit(
            eventType,
            response,
            detail: cancelled ? response.cancelledBy : '',
            occurredAt: cancelled ? response.cancelledAt : null,
            fromLocalWrite: localWrite,
          );
        }
      }

      if (delta.hasNewNotes) {
        final newest = delta.newNotes.last;

        emit(
          NotificationEventType.responderNote,
          response,
          detail: _preview(newest.text),
          itemCount: delta.newNotes.length,
          idKey: _safeId(ResponseChangeTracker.noteKey(newest)),
          occurredAt: newest.createdAt,
        );
      }

      if (delta.hasNewAttachments) {
        // parseAll lists attachments newest first.
        final newest = delta.newAttachments.first;

        emit(
          NotificationEventType.responderAttachment,
          response,
          detail: _attachmentDetail(newest),
          itemCount: delta.newAttachments.length,
          idKey: fnv1a(newest.url),
          occurredAt: newest.uploadedAt,
        );
      }

      // A genuine change with no notification of its own (assignment, ETA,
      // hold, status moves, dispatch instructions from a colleague) still
      // gets the chime. Notes and files chime through their notification.
      if (delta.shouldChime && !delta.hasNewNotes && !delta.hasNewAttachments) {
        controller.add(ReportUpdateActivity(reportID: response.reportID));
      }
    }

    controller = StreamController<StationActivity>(
      onListen: () {
        subscription = query.snapshots().listen(
          (snapshot) {
            for (final change in snapshot.docChanges) {
              final data = change.doc.data();
              if (data == null) continue;

              final response = ResponseModel.tryFromMap(change.doc.id, data);
              if (response == null) continue;

              if (change.type == DocumentChangeType.removed) {
                // Only responses being actively worked surface events.
                tracker.forget(response.responseID);
                unawaited(dropReportListener(response.reportID));
                continue;
              }

              if (!caughtUp) {
                tracker.seed(response);
                syncReportListener(response);
                continue;
              }

              if (change.type == DocumentChangeType.added) {
                tracker.seed(response);
                syncReportListener(response);
                // A response that shows up already closed (cancelled before it
                // reached this station's query) is history, not a new report.
                if (!response.status.isClosed) {
                  emit(NotificationEventType.newReport, response);
                }
                continue;
              }

              if (change.type == DocumentChangeType.modified) {
                handleModified(
                  response,
                  localWrite: change.doc.metadata.hasPendingWrites,
                );
              }
            }

            caughtUp = true;
          },
          onError: controller.addError,
        );
      },
      onCancel: () async {
        await subscription?.cancel();

        for (final id in reportSubs.keys.toList()) {
          await dropReportListener(id);
        }
      },
    );

    return controller.stream;
  }

  static String _preview(String text) {
    final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    return flat.length <= _notePreviewLength
        ? flat
        : '${flat.substring(0, _notePreviewLength).trimRight()}...';
  }

  /// `a photo (scene.jpg)`, `a PDF`, ...
  static String _attachmentDetail(ResponderAttachment item) {
    final label = switch (item.kind) {
      ResponderAttachmentKind.image => 'a photo',
      ResponderAttachmentKind.video => 'a video',
      ResponderAttachmentKind.audio => 'an audio recording',
      ResponderAttachmentKind.pdf => 'a PDF',
      ResponderAttachmentKind.other => 'a file',
    };

    return item.fileName.isEmpty ? label : '$label (${item.fileName})';
  }

  /// A Firestore-document-ID-safe form of [raw].
  static String _safeId(String raw) =>
      raw.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  static NotificationEventType? _eventTypeForStatus(ReportStatus status) {
    switch (status) {
      case ReportStatus.dispatched:
        return NotificationEventType.dispatched;
      case ReportStatus.onScene:
        return NotificationEventType.onScene;
      case ReportStatus.resolved:
        return NotificationEventType.resolved;
      case ReportStatus.cancelled:
        return NotificationEventType.cancelled;
      case ReportStatus.pending:
      case ReportStatus.accepted:
      case ReportStatus.held:
        return null;
    }
  }
}
