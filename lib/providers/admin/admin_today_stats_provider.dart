import 'package:flutter_riverpod/flutter_riverpod.dart';
import '/services/clock/app_clock.dart';

import '/enum/report_status.dart';
import '/providers/admin/global_report_provider.dart';
import '/utils/response_time_series.dart';

/// The numbers of the Super Admin's "Today" row, across all departments.
class AdminTodayStats {
  /// Incidents that are not resolved yet, right now.
  final int activeIncidents;

  /// Reports created since midnight (local time).
  final int newToday;

  /// Reports resolved since midnight.
  final int resolvedToday;

  /// Mean dispatch-to-completion time of today's completed responses, or null
  /// when none was completed yet.
  final Duration? averageResponse;

  /// How many completed responses [averageResponse] is made of.
  final int responseCount;

  const AdminTodayStats({
    required this.activeIncidents,
    required this.newToday,
    required this.resolvedToday,
    required this.averageResponse,
    required this.responseCount,
  });
}

/// null until the reports stream has delivered.
final adminTodayStatsProvider = Provider.autoDispose<AdminTodayStats?>((ref) {
  final reports = ref.watch(globalReportsProvider).value;

  if (reports == null) return null;

  final now = AppClock.now();
  final midnight = DateTime(now.year, now.month, now.day);

  bool isToday(DateTime? t) => t != null && !t.toLocal().isBefore(midnight);

  final today = buildResponseTimeSeries(
    ResponseTimeSample.fromReports(reports),
    ResponseTimeFrame.day,
    now: now,
  ).last;

  return AdminTodayStats(
    activeIncidents:
        reports.where((r) => r.status != ReportStatus.resolved).length,
    newToday: reports.where((r) => isToday(r.createdAt)).length,
    resolvedToday: reports.where((r) => isToday(r.resolvedAt)).length,
    averageResponse: today.average,
    responseCount: today.count,
  );
});
