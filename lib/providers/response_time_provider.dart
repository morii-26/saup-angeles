import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/admin/global_report_provider.dart';
import '/utils/response_time_series.dart';
import '/viewmodels/reports_viewmodel.dart';

/// The time frame picked on the Average Response Time card. Shared by the card
/// and the "Avg Response Time" stat card, so the two always agree.
class ResponseTimeFrameNotifier extends Notifier<ResponseTimeFrame> {
  @override
  ResponseTimeFrame build() => ResponseTimeFrame.week;

  void select(ResponseTimeFrame frame) => state = frame;
}

final responseTimeFrameProvider =
    NotifierProvider<ResponseTimeFrameNotifier, ResponseTimeFrame>(
  ResponseTimeFrameNotifier.new,
);

/// Dispatcher: the station's response times, grouped by the selected frame.
/// Re-computed whenever a report changes or the frame is switched.
final responseTimeSeriesProvider =
    Provider.autoDispose<List<ResponseTimeBucket>>((ref) {
  final reports = ref.watch(reportProvider.select((s) => s.reports));
  final frame = ref.watch(responseTimeFrameProvider);

  return buildResponseTimeSeries(ResponseTimeSample.fromReports(reports), frame);
});

/// Super Admin: every service's response time across all departments. null
/// until the reports stream has delivered.
final globalResponseTimeSeriesProvider =
    Provider.autoDispose<List<ResponseTimeBucket>?>((ref) {
  final reports = ref.watch(globalReportsProvider).value;
  final frame = ref.watch(responseTimeFrameProvider);

  if (reports == null) return null;

  return buildResponseTimeSeries(ResponseTimeSample.fromReports(reports), frame);
});
