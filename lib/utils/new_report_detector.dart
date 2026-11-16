import '/enum/report_status.dart';

/// Tells a report that has just ARRIVED apart from the ones the live reports
/// stream merely re-delivers (page load, tab switch, a status change, a
/// resubscribe), so the alert sound plays once per new report and never on a
/// refresh. Pure Dart: no Flutter, Firestore or audio.
///
/// Rules:
///  * The first list it sees is the baseline: everything already in it is
///    "seen", nothing alerts (otherwise every page load would ring).
///  * A report alerts the FIRST time its ID appears after that, and only while
///    it is still pending. One that is already accepted / dispatched / on
///    scene / resolved on arrival was handled by someone else.
///  * An SMS report never alerts: a dispatcher ingests it themselves, so they
///    already know it exists. It is still remembered as seen.
///  * IDs are remembered for the whole session, so a report that leaves the
///    list and comes back (a re-route, a resubscribe) does not ring twice.
class NewReportDetector {
  final Set<String> _seen = {};
  bool _baselined = false;

  /// True once the baseline list has been taken.
  bool get hasBaseline => _baselined;

  /// Feeds the current list. Returns the IDs of the reports that are new
  /// since the previous call and should alert (empty on the first call).
  List<String> check(
    Iterable<({String id, ReportStatus status, bool isSms})> current,
  ) {
    final fresh = <String>[];

    for (final report in current) {
      final firstSight = _seen.add(report.id);

      if (firstSight &&
          _baselined &&
          !report.isSms &&
          report.status == ReportStatus.pending) {
        fresh.add(report.id);
      }
    }

    _baselined = true;

    return fresh;
  }

  /// Forgets everything (a different dispatcher signed in).
  void reset() {
    _seen.clear();
    _baselined = false;
  }
}
