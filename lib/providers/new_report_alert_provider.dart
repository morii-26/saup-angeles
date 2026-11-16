import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/report_status.dart';
import '/enum/report_type.dart';
import '/models/report_model.dart';
import '/providers/auth_provider.dart';
import '/services/audio/new_report_sound.dart';
import '/utils/new_report_detector.dart';
import '/viewmodels/reports_viewmodel.dart';

/// Plays the alert sound when a brand-new report reaches the signed-in
/// dispatcher's station queue. Watch it once from the dispatcher dashboard
/// (it holds no state of its own).
///
/// It rings only for a report ID it has not seen before (see
/// [NewReportDetector]), so none of these ring: the first load of the list,
/// switching tabs (each tab restarts the reports stream), a status change,
/// an edit, or a refresh. SMS reports (source 'sms') never ring: the
/// dispatcher ingests those themselves.
final newReportAlertProvider = Provider<void>((ref) {
  // A different dispatcher starts clean (this provider is rebuilt).
  ref.watch(currentDispatcherProvider.select((d) => d?.uid));

  final detector = NewReportDetector();

  Iterable<({String id, ReportStatus status, bool isSms})> snapshot(
    List<ReportModel> reports,
  ) =>
      reports.map(
        (r) => (
          id: r.reportID,
          status: r.status,
          // Older SMS reports are preCallGuidance with source == 'sms'.
          isSms: r.source.trim().toLowerCase() == 'sms' ||
              r.reportType == ReportType.sms,
        ),
      );

  // If the list is already loaded when this starts, it is the baseline.
  final initial = ref.read(reportProvider);

  if (!initial.isLoading && initial.reports.isNotEmpty) {
    detector.check(snapshot(initial.reports));
  }

  ref.listen(reportProvider, (previous, next) {
    // While (re)subscribing the list is not trustworthy yet.
    if (next.isLoading) return;

    // Only the reports list matters, not other state changes (reporter names
    // arriving, an error message).
    if (previous != null && identical(previous.reports, next.reports)) return;

    final fresh = detector.check(snapshot(next.reports));

    if (fresh.isNotEmpty) {
      // One sound however many arrived together.
      ref.read(newReportSoundProvider).play();
    }
  });
});
