import '/enum/shift_exception_type.dart';
import '/enum/shift_pattern.dart';
import 'schedule_time.dart';

/// Plain-language problems with a shift's input, or null when it is fine.
/// Shared by the repository (the authority) and, later, the Create Shift
/// dialog, so both say the same thing.
String? validateShiftInput({
  required List<int> daysOfWeek,
  required String startTime,
  required String endTime,
  String effectiveFrom = '',
  String effectiveUntil = '',
  ShiftPattern pattern = ShiftPattern.weekly,
  int cycleLengthDays = 0,
  List<int> cycleWorkDays = const [],
  String cycleStartDate = '',
}) {
  if (pattern == ShiftPattern.weekly) {
    if (daysOfWeek.isEmpty) return 'Pick at least one day of the week.';

    if (daysOfWeek.any((d) => d < 1 || d > 7)) {
      return 'Days must be between Monday and Sunday.';
    }
  } else {
    if (cycleLengthDays < kMinCycleDays || cycleLengthDays > kMaxCycleDays) {
      return 'The cycle must be between $kMinCycleDays and '
          '$kMaxCycleDays days long.';
    }

    if (cycleWorkDays.isEmpty) {
      return 'Pick at least one work day in the cycle.';
    }

    if (cycleWorkDays.any((d) => d < 1 || d > cycleLengthDays)) {
      return 'Work days must fall inside the cycle.';
    }

    if (cycleWorkDays.toSet().length >= cycleLengthDays) {
      return 'At least one day of the cycle must be a day off.';
    }

    if (parseDateKey(cycleStartDate) == null) {
      return 'Pick the date the cycle starts on (its day 1).';
    }
  }

  if (parseClockMinutes(startTime) == null) {
    return 'Enter the start time as hours and minutes, for example 20:00.';
  }

  if (parseClockMinutes(endTime) == null) {
    return 'Enter the end time as hours and minutes, for example 08:00.';
  }

  final from = effectiveFrom.trim();
  final until = effectiveUntil.trim();

  if (from.isNotEmpty && parseDateKey(from) == null) {
    return 'The "starts on" date is not a valid date.';
  }

  if (until.isNotEmpty && parseDateKey(until) == null) {
    return 'The "ends on" date is not a valid date.';
  }

  if (from.isNotEmpty && until.isNotEmpty && from.compareTo(until) > 0) {
    return 'The "ends on" date cannot be before the "starts on" date.';
  }

  return null;
}

/// Plain-language problems with a one-off exception's input, or null.
String? validateExceptionInput({
  required ShiftExceptionType type,
  required String date,
  String startTime = '',
  String endTime = '',
}) {
  if (parseDateKey(date) == null) return 'Pick a valid date.';

  if (type == ShiftExceptionType.extra) {
    if (parseClockMinutes(startTime) == null ||
        parseClockMinutes(endTime) == null) {
      return 'An extra shift needs a start and an end time, for example '
          '08:00 and 16:00.';
    }

    if (parseClockMinutes(startTime) == parseClockMinutes(endTime)) {
      // For a regular shift equal times mean 24 hours; for a one-off extra
      // that is far more likely a typo.
      return 'The start and end time of an extra shift cannot be the same.';
    }
  }

  if (type == ShiftExceptionType.overtime &&
      parseClockMinutes(endTime) == null) {
    return 'Overtime needs the new end time, for example 10:00.';
  }

  return null;
}
