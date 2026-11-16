import '/models/report_model.dart';
import '/services/clock/app_clock.dart';

/// The time frames the Average Response Time card can group by.
enum ResponseTimeFrame {
  day('Per Day', 'Today', 7),
  week('Per Week', 'This week', 8),
  month('Per Month', 'This month', 12),
  year('Per Year', 'This year', 5);

  const ResponseTimeFrame(this.label, this.currentLabel, this.bucketCount);

  /// Text of the filter button.
  final String label;

  /// Name of the newest (current) period.
  final String currentLabel;

  /// How many periods the chart shows, ending with the current one.
  final int bucketCount;
}

/// One response's dispatch and completion times. The unit that is averaged.
class ResponseTimeSample {
  final DateTime? dispatchedAt;
  final DateTime? resolvedAt;

  const ResponseTimeSample({this.dispatchedAt, this.resolvedAt});

  /// Dispatch -> resolution, or null when either time is missing or they are
  /// out of order. A response resolved without ever being sent has no response
  /// time; counting it as zero would drag the average down.
  Duration? get duration {
    final start = dispatchedAt;
    final end = resolvedAt;

    if (start == null || end == null) return null;

    final d = end.difference(start);

    return d.isNegative ? null : d;
  }

  /// One sample per response. A report that carries its responses (the Super
  /// Admin's view: every service's response) counts each of them; a report
  /// that is already "as seen by" one station (the dispatcher's view) counts
  /// once, with that station's own times.
  static List<ResponseTimeSample> fromReports(Iterable<ReportModel> reports) {
    final samples = <ResponseTimeSample>[];

    for (final report in reports) {
      if (report.allResponses.isNotEmpty) {
        for (final response in report.allResponses) {
          samples.add(ResponseTimeSample(
            dispatchedAt: response.dispatchedAt,
            resolvedAt: response.resolvedAt,
          ));
        }
      } else {
        samples.add(ResponseTimeSample(
          dispatchedAt: report.dispatchedAt,
          resolvedAt: report.resolvedAt,
        ));
      }
    }

    return samples;
  }
}

/// The average response time of one period.
class ResponseTimeBucket {
  /// First instant of the period (local time).
  final DateTime start;

  /// Short axis label ("Mon 3", "Oct 27", "Nov", "2026").
  final String label;

  /// Full description for the hover tooltip.
  final String description;

  /// Mean response time, or null when nothing was completed in the period.
  final Duration? average;

  /// How many completed responses the average is made of.
  final int count;

  const ResponseTimeBucket({
    required this.start,
    required this.label,
    required this.description,
    required this.average,
    required this.count,
  });
}

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _monthsLong = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

DateTime _startOfPeriod(ResponseTimeFrame frame, DateTime now, int back) {
  switch (frame) {
    case ResponseTimeFrame.day:
      return DateTime(now.year, now.month, now.day - back);
    case ResponseTimeFrame.week:
      // Weeks run Monday to Sunday. (The DateTime constructor rolls days over
      // month ends, and unlike subtracting a Duration it is DST-safe.)
      return DateTime(now.year, now.month, now.day - (now.weekday - 1) - 7 * back);
    case ResponseTimeFrame.month:
      return DateTime(now.year, now.month - back, 1);
    case ResponseTimeFrame.year:
      return DateTime(now.year - back, 1, 1);
  }
}

DateTime _endOfPeriod(ResponseTimeFrame frame, DateTime start) {
  switch (frame) {
    case ResponseTimeFrame.day:
      return DateTime(start.year, start.month, start.day + 1);
    case ResponseTimeFrame.week:
      return DateTime(start.year, start.month, start.day + 7);
    case ResponseTimeFrame.month:
      return DateTime(start.year, start.month + 1, 1);
    case ResponseTimeFrame.year:
      return DateTime(start.year + 1, 1, 1);
  }
}

String _label(ResponseTimeFrame frame, DateTime start) {
  switch (frame) {
    case ResponseTimeFrame.day:
      return '${_weekdays[start.weekday - 1]} ${start.day}';
    case ResponseTimeFrame.week:
      return '${_months[start.month - 1]} ${start.day}';
    case ResponseTimeFrame.month:
      return _months[start.month - 1];
    case ResponseTimeFrame.year:
      return '${start.year}';
  }
}

String _description(ResponseTimeFrame frame, DateTime start) {
  switch (frame) {
    case ResponseTimeFrame.day:
      return '${_weekdays[start.weekday - 1]}, ${_months[start.month - 1]} '
          '${start.day}, ${start.year}';
    case ResponseTimeFrame.week:
      final last = DateTime(start.year, start.month, start.day + 6);

      return 'Week of ${_months[start.month - 1]} ${start.day} - '
          '${_months[last.month - 1]} ${last.day}, ${last.year}';
    case ResponseTimeFrame.month:
      return '${_monthsLong[start.month - 1]} ${start.year}';
    case ResponseTimeFrame.year:
      return '${start.year}';
  }
}

/// Groups [samples] into [frame].bucketCount periods ending with the one that
/// contains [now], oldest first, and averages each.
///
/// A response belongs to the period in which it was RESOLVED (completed):
/// that is when its response time becomes known, so it never moves between
/// periods afterwards. Periods with nothing completed have a null average.
List<ResponseTimeBucket> buildResponseTimeSeries(
  Iterable<ResponseTimeSample> samples,
  ResponseTimeFrame frame, {
  DateTime? now,
}) {
  final anchor = (now ?? AppClock.now()).toLocal();

  // Only samples that have a usable duration, with their local resolved time.
  final usable = <({DateTime resolved, Duration duration})>[];

  for (final sample in samples) {
    final duration = sample.duration;

    if (duration == null) continue;

    usable.add((resolved: sample.resolvedAt!.toLocal(), duration: duration));
  }

  final buckets = <ResponseTimeBucket>[];

  for (var back = frame.bucketCount - 1; back >= 0; back--) {
    final start = _startOfPeriod(frame, anchor, back);
    final end = _endOfPeriod(frame, start);

    var totalMicroseconds = 0;
    var count = 0;

    for (final item in usable) {
      if (!item.resolved.isBefore(start) && item.resolved.isBefore(end)) {
        totalMicroseconds += item.duration.inMicroseconds;
        count++;
      }
    }

    buckets.add(ResponseTimeBucket(
      start: start,
      label: _label(frame, start),
      description: _description(frame, start),
      average:
          count == 0 ? null : Duration(microseconds: totalMicroseconds ~/ count),
      count: count,
    ));
  }

  return buckets;
}
