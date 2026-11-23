import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:capstone_web/enum/emergency_type.dart';
import 'package:capstone_web/enum/report_status.dart';
import 'package:capstone_web/enum/report_type.dart';
import 'package:capstone_web/models/report_model.dart';
import 'package:capstone_web/utils/prank_cases.dart';

void main() {
  ReportModel report(
    String id, {
    String userID = 'u1',
    ReportStatus status = ReportStatus.pending,
    bool isPrank = false,
    DateTime? createdAt,
    DateTime? flaggedAt,
  }) =>
      ReportModel(
        additionalInformation: '',
        attachments: const [],
        createdAt: createdAt ?? DateTime(2026, 11, 23, 9),
        description: 'd',
        location: GeoPoint(15.16, 120.59),
        referenceNumber: 'SA-$id',
        reportID: id,
        status: status,
        emergencyType: EmergencyType.fire,
        reportType: ReportType.normal,
        userID: userID,
        victims: const [],
        guidanceAnswers: const [],
        isPrank: isPrank,
        prankFlaggedAt: flaggedAt,
      );

  List<String> ids(List<ReportModel> l) => [for (final r in l) r.reportID];

  test('flagged reports first; same-user pending reports are related', () {
    final cases = buildPrankCases([
      report('a', isPrank: true),
      report('b'),
      report('c', userID: 'u2'),
    ]);

    expect(ids(cases.flagged), ['a']);
    expect(ids(cases.relatedPending), ['b']);
  });

  test('only pending reports of the sender are related', () {
    final cases = buildPrankCases([
      report('a', isPrank: true),
      report('b', status: ReportStatus.resolved),
      report('c', status: ReportStatus.dispatched),
      report('d', status: ReportStatus.cancelled),
      report('e'),
    ]);

    expect(ids(cases.relatedPending), ['e']);
  });

  test('a second flagged report is never listed as related', () {
    final cases = buildPrankCases([
      report('a', isPrank: true),
      report('b', isPrank: true),
    ]);

    expect(ids(cases.flagged).toSet(), {'a', 'b'});
    expect(cases.relatedPending, isEmpty);
  });

  test('guest reports (no userID) stand alone', () {
    final cases = buildPrankCases([
      report('a', userID: '', isPrank: true),
      report('b', userID: ''),
    ]);

    expect(ids(cases.flagged), ['a']);
    expect(cases.relatedPending, isEmpty);
  });

  test('most recently flagged first; related grouped by sender, newest first',
      () {
    final cases = buildPrankCases([
      report('f1', userID: 'u1', isPrank: true, flaggedAt: DateTime(2026, 11, 20)),
      report('f2', userID: 'u2', isPrank: true, flaggedAt: DateTime(2026, 11, 22)),
      report('p1old', userID: 'u1', createdAt: DateTime(2026, 11, 1)),
      report('p2', userID: 'u2', createdAt: DateTime(2026, 11, 5)),
      report('p1new', userID: 'u1', createdAt: DateTime(2026, 11, 10)),
    ]);

    expect(ids(cases.flagged), ['f2', 'f1']);
    expect(ids(cases.relatedPending), ['p2', 'p1new', 'p1old']);
  });

  test('no flagged reports means nothing is listed', () {
    final cases = buildPrankCases([report('a'), report('b')]);

    expect(cases.isEmpty, isTrue);
  });

  group('partitionPrankHeldReports', () {
    List<String> held(List<ReportModel> l, [Set<String> restricted = const {}]) =>
        ids(partitionPrankHeldReports(l, restricted).held);
    List<String> visible(List<ReportModel> l, [Set<String> restricted = const {}]) =>
        ids(partitionPrankHeldReports(l, restricted).visible);

    test('holds the flagged report and the sender\'s other pending reports', () {
      final all = [
        report('a', isPrank: true),
        report('b'),
        report('c', userID: 'u2'),
      ];

      expect(held(all), ['a', 'b']);
      expect(visible(all), ['c']);
    });

    test('keeps the sender\'s non-pending reports in the tables', () {
      final all = [
        report('a', isPrank: true),
        report('b', status: ReportStatus.resolved),
        report('c', status: ReportStatus.dispatched),
        report('d', status: ReportStatus.accepted),
        report('e', status: ReportStatus.cancelled),
        report('f'),
      ];

      expect(held(all), ['a', 'f']);
      expect(visible(all), ['b', 'c', 'd', 'e']);
    });

    test('a flagged report is held whatever its status', () {
      final all = [report('a', isPrank: true, status: ReportStatus.resolved)];

      expect(held(all), ['a']);
    });

    test('un-flagging brings everything back', () {
      final all = [report('a'), report('b')];

      expect(held(all), isEmpty);
      expect(visible(all), ['a', 'b']);
    });

    test('a guest flagged report is held alone', () {
      final all = [
        report('a', userID: '', isPrank: true),
        report('b', userID: ''),
      ];

      expect(held(all), ['a']);
      expect(visible(all), ['b']);
    });

    test('a restricted sender\'s pending reports are held, others are not', () {
      final all = [
        report('a'),
        report('b', status: ReportStatus.resolved),
        report('c', userID: 'u2'),
      ];

      expect(held(all, {'u1'}), ['a']);
      expect(visible(all, {'u1'}), ['b', 'c']);
    });
  });
}
