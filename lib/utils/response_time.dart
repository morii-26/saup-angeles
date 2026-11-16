import '/models/report_model.dart';

/// Mean of (resolvedAt - dispatchedAt) over [reports], or null when no
/// report qualifies.
///
/// A report qualifies only if it has BOTH timestamps and they are in order.
/// Reports resolved without ever being dispatched have no response time, so
/// they are left out of the total and the count alike; counting them as
/// zero would drag the average down.
Duration? averageResponseTime(Iterable<ReportModel> reports) {
  var totalMicroseconds = 0;
  var count = 0;

  for (final report in reports) {
    final dispatchedAt = report.dispatchedAt;
    final resolvedAt = report.resolvedAt;

    if (dispatchedAt == null || resolvedAt == null) continue;

    final duration = resolvedAt.difference(dispatchedAt);
    if (duration.isNegative) continue;

    totalMicroseconds += duration.inMicroseconds;
    count++;
  }

  if (count == 0) return null;

  return Duration(microseconds: totalMicroseconds ~/ count);
}

/// "14 mins", "1 min", "<1 min", "1h 05m", or "N/A" for null.
String formatResponseTime(Duration? duration) {
  if (duration == null) return 'N/A';

  final totalMinutes = (duration.inSeconds / 60).round();

  if (totalMinutes < 1) return '<1 min';

  if (totalMinutes < 60) {
    return '$totalMinutes ${totalMinutes == 1 ? 'min' : 'mins'}';
  }

  final hours = totalMinutes ~/ 60;
  final minutes = totalMinutes % 60;

  return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
}