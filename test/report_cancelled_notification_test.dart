import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:capstone_web/enum/emergency_type.dart';
import 'package:capstone_web/enum/report_status.dart';
import 'package:capstone_web/enum/report_type.dart';
import 'package:capstone_web/models/notification_alert_model.dart';
import 'package:capstone_web/models/report_model.dart';
import 'package:capstone_web/models/response_model.dart';
import 'package:capstone_web/utils/response_change_tracker.dart';

void main() {
  ResponseModel response(
    ReportStatus status, {
    String cancelledBy = '',
    DateTime? cancelledAt,
  }) =>
      ResponseModel(
        responseID: 'r1_fire',
        reportID: 'r1',
        serviceType: EmergencyType.fire,
        serviceID: 'BFP-01',
        status: status,
        cancelledBy: cancelledBy,
        cancelledAt: cancelledAt,
      );

  ReportModel report(ResponseModel r) => ReportModel(
        additionalInformation: '',
        attachments: const [],
        createdAt: DateTime(2026, 11, 23, 9),
        description: 'Kitchen fire',
        location: GeoPoint(15.1621588, 120.5939954),
        referenceNumber: 'SA-0001',
        reportID: 'r1',
        status: ReportStatus.pending,
        emergencyType: EmergencyType.fire,
        reportType: ReportType.normal,
        userID: 'u1',
        victims: const [],
        guidanceAnswers: const [],
      ).asSeenBy(r);

  group('ResponseChangeTracker and cancellation', () {
    test('a response first seen already cancelled reports no change', () {
      final tracker = ResponseChangeTracker();
      final cancelled = response(ReportStatus.cancelled, cancelledBy: 'reporter');

      tracker.seed(cancelled);
      final delta = tracker.apply(cancelled);

      expect(delta.statusChanged, isFalse);
      expect(delta.materialChange, isFalse);
      expect(delta.shouldChime, isFalse);
    });

    test('moving into cancelled is a status change but never a chime', () {
      final tracker = ResponseChangeTracker()
        ..seed(response(ReportStatus.accepted));

      final delta = tracker.apply(
        response(ReportStatus.cancelled, cancelledBy: 'reporter'),
      );

      expect(delta.statusChanged, isTrue);
      expect(delta.status, ReportStatus.cancelled);
      expect(delta.isActive, isFalse);
      // The cancelled notification rings the chime itself; the generic
      // report-update chime must not ring a second time.
      expect(delta.shouldChime, isFalse);
    });

    test('a re-delivery of the cancelled document changes nothing', () {
      final tracker = ResponseChangeTracker()
        ..seed(response(ReportStatus.accepted));
      final cancelled = response(ReportStatus.cancelled, cancelledBy: 'reporter');

      tracker.apply(cancelled);
      final again = tracker.apply(cancelled);

      expect(again.statusChanged, isFalse);
      expect(again.materialChange, isFalse);
    });

    test('an open response still chimes on a genuine change', () {
      final tracker = ResponseChangeTracker()
        ..seed(response(ReportStatus.accepted));

      final delta = tracker.apply(response(ReportStatus.dispatched));

      expect(delta.shouldChime, isTrue);
    });
  });

  group('NotificationAlertModel cancelled', () {
    test('has a stable ID, so a replay maps onto the same log entry', () {
      final first = NotificationAlertModel.fromEvent(
        type: NotificationEventType.cancelled,
        report: report(response(ReportStatus.cancelled)),
        detail: NotificationAlertModel.cancelledByReporter,
      );
      final replay = NotificationAlertModel.fromEvent(
        type: NotificationEventType.cancelled,
        report: report(
          response(
            ReportStatus.cancelled,
            cancelledAt: DateTime(2026, 11, 23, 10),
          ),
        ),
        detail: NotificationAlertModel.cancelledByReporter,
      );

      expect(first.id, 'r1_cancelled');
      expect(replay.id, first.id);
    });

    test('uses the station\'s cancelledAt as its time', () {
      final at = DateTime(2026, 11, 23, 10, 15);
      final alert = NotificationAlertModel.fromEvent(
        type: NotificationEventType.cancelled,
        report: report(response(ReportStatus.cancelled, cancelledAt: at)),
        detail: NotificationAlertModel.cancelledByReporter,
      );

      expect(alert.occurredAt, at);
      expect(alert.emergencyType, EmergencyType.fire);
    });

    test('names who cancelled and the reference number', () {
      NotificationAlertModel alert(String by) => NotificationAlertModel.fromEvent(
            type: NotificationEventType.cancelled,
            report: report(response(ReportStatus.cancelled)),
            detail: by,
          );

      expect(
        alert(NotificationAlertModel.cancelledByReporter).message,
        'The reporter cancelled report SA-0001.',
      );
      expect(
        alert(NotificationAlertModel.cancelledByDispatcher).message,
        'A dispatcher cancelled report SA-0001.',
      );
      expect(alert('').message, contains('SA-0001'));
    });

    test('survives the Firestore round trip', () {
      final alert = NotificationAlertModel.fromEvent(
        type: NotificationEventType.cancelled,
        report: report(response(ReportStatus.cancelled)),
        detail: NotificationAlertModel.cancelledByReporter,
      );

      final restored = NotificationAlertModel.tryFromMap(alert.toMap());

      expect(restored, isNotNull);
      expect(restored!.type, NotificationEventType.cancelled);
      expect(restored.detail, NotificationAlertModel.cancelledByReporter);
      expect(restored.message, alert.message);
    });
  });
}
