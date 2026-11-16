import '/enum/shift_exception_type.dart';
import 'schedule_time.dart';

/// Plain-language labels for the Schedule tab. Pure Dart, so they are unit
/// tested without Flutter.

/// Index 0 = Monday (DateTime.weekday - 1).
const List<String> kWeekdayShort = [
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

/// [1,2,3,4,5] -> "Mon–Fri", [1,3,5] -> "Mon, Wed, Fri", all seven -> "Every
/// day". Runs of three or more days are shortened to a range.
String daysSummary(List<int> days) {
  final sorted = days.where((d) => d >= 1 && d <= 7).toSet().toList()..sort();

  if (sorted.isEmpty) return 'No days';
  if (sorted.length == 7) return 'Every day';

  final parts = <String>[];
  var i = 0;

  while (i < sorted.length) {
    var j = i;

    while (j + 1 < sorted.length && sorted[j + 1] == sorted[j] + 1) {
      j++;
    }

    if (j - i + 1 >= 3) {
      parts.add('${kWeekdayShort[sorted[i] - 1]}–${kWeekdayShort[sorted[j] - 1]}');
    } else {
      for (var k = i; k <= j; k++) {
        parts.add(kWeekdayShort[sorted[k] - 1]);
      }
    }

    i = j + 1;
  }

  return parts.join(', ');
}

/// A rotating cycle in words: length 4, work days [1] -> "1 day on, 3 days
/// off"; work days that are not one block from day 1 are listed instead
/// ("Works days 1 and 3 of every 4").
String cycleSummary(int length, List<int> workDays) {
  final work = workDays.where((d) => d >= 1 && d <= length).toSet().toList()
    ..sort();

  if (length < 1 || work.isEmpty) return 'No work days';

  String days(int n) => n == 1 ? '1 day' : '$n days';

  final block = work.length == work.last && work.first == 1;

  if (block) {
    final off = length - work.length;

    return off == 0
        ? '${days(work.length)} on'
        : '${days(work.length)} on, ${days(off)} off';
  }

  final list = work.length == 1
      ? 'day ${work.first}'
      : 'days ${work.sublist(0, work.length - 1).join(', ')} and ${work.last}';

  return 'Works $list of every $length';
}

/// 720 -> "12 h", 90 -> "1 h 30 min", 45 -> "45 min".
String durationLabel(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;

  if (h == 0) return '$m min';
  if (m == 0) return '$h h';

  return '$h h $m min';
}

/// "20:00–08:00 (+1)": the "+1" marks a shift that ends the next day. Equal
/// start and end is a 24-hour shift, which also ends the next day.
String timesLabel(String startTime, String endTime) {
  final start = parseClockMinutes(startTime);
  final end = parseClockMinutes(endTime);
  final nextDay = start != null && end != null && end <= start;

  return '$startTime–$endTime${nextDay ? ' (+1)' : ''}';
}

String exceptionTypeLabel(ShiftExceptionType type) {
  switch (type) {
    case ShiftExceptionType.leave:
      return 'Leave';
    case ShiftExceptionType.swap:
      return 'Swapped away';
    case ShiftExceptionType.extra:
      return 'Extra shift';
    case ShiftExceptionType.overtime:
      return 'Overtime';
  }
}
