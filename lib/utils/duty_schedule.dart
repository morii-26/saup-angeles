import '/enum/shift_exception_type.dart';
import '/enum/shift_owner_type.dart';
import '/models/shift_exception_model.dart';
import '/models/shift_model.dart';
import 'schedule_time.dart';

/// Why [evaluateDuty] answered the way it did.
enum DutyReason {
  /// Inside a shift of the weekly pattern.
  scheduled,

  /// Past the normal end of a shift, covered by an overtime exception.
  overtime,

  /// Inside an extra window (including covering someone's swapped shift).
  extra,

  /// A shift is running but this responder or their team is on leave (or has
  /// swapped it away).
  onLeave,

  /// No shift covers this moment.
  notScheduled,
}

class DutyDecision {
  final bool onDuty;
  final DutyReason reason;

  /// The shift window that decided it, as wall-clock values in the schedule's
  /// timezone (UTC-flagged "naive" DateTimes, not instants). Null for
  /// [DutyReason.notScheduled].
  final DateTime? windowStart;
  final DateTime? windowEnd;

  const DutyDecision({
    required this.onDuty,
    required this.reason,
    this.windowStart,
    this.windowEnd,
  });
}

class _Window {
  final DateTime start;
  final DateTime end;
  final DutyReason reason;

  const _Window(this.start, this.end, this.reason);

  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);
}

/// Is this responder supposed to be working at [now]?
///
/// A pure function: it reads nothing and writes nothing, so the same logic can
/// drive the dashboard, and be ported 1:1 to the Cloud Function that keeps
/// `responders.isOnDuty` up to date.
///
/// [shifts] and [exceptions] may be the whole station's: only the ones that
/// belong to this responder or to their team ([teamId], '' = no team) count.
///
///  * The responder follows their team's shifts and their own personal shifts.
///  * A personal exception (leave, swap, overtime) applies to every shift the
///    responder follows; a team exception applies to that team's shifts only.
///  * Extra windows add duty; leave and swap only remove the shift that STARTS
///    on the exception's date.
///  * Shifts are at most 24 hours, so only shifts that started today or
///    yesterday (local date) can be running now.
DutyDecision evaluateDuty({
  required DateTime now,
  required String responderId,
  required List<ShiftModel> shifts,
  required List<ShiftExceptionModel> exceptions,
  String teamId = '',
  Duration utcOffset = phUtcOffset,
}) {
  // Wall-clock "now" in the schedule's timezone, as a UTC-flagged value so it
  // compares with the windows below.
  final local = now.toUtc().add(utcOffset);
  final today = DateTime.utc(local.year, local.month, local.day);
  final dates = [today.subtract(const Duration(days: 1)), today];

  bool isMine(ShiftOwnerType type, String id) =>
      (type == ShiftOwnerType.responder && id == responderId) ||
      (type == ShiftOwnerType.team && teamId.isNotEmpty && id == teamId);

  final windows = <_Window>[];
  final leaveWindows = <_Window>[];

  for (final shift in shifts) {
    if (!isMine(shift.ownerType, shift.ownerID)) continue;

    for (final date in dates) {
      if (!shift.runsOn(date)) continue;

      final start = date.add(Duration(minutes: shift.startMinutes));
      final end = start.add(Duration(minutes: shift.durationMinutes));
      final key = dateKey(date);

      var suppressed = false;
      DateTime? extendedEnd;

      for (final ex in exceptions) {
        if (ex.date != key) continue;

        final applies =
            (ex.ownerType == ShiftOwnerType.responder &&
                ex.ownerID == responderId) ||
            (ex.ownerType == shift.ownerType && ex.ownerID == shift.ownerID);

        if (!applies) continue;

        switch (ex.type) {
          case ShiftExceptionType.leave:
          case ShiftExceptionType.swap:
            suppressed = true;
          case ShiftExceptionType.overtime:
            // The first time after the shift starts that the clock reads the
            // overtime end time. It can only extend the shift.
            var overtimeEnd = date.add(Duration(minutes: ex.endMinutes));

            while (!overtimeEnd.isAfter(start)) {
              overtimeEnd = overtimeEnd.add(const Duration(days: 1));
            }

            if (overtimeEnd.isAfter(end) &&
                (extendedEnd == null || overtimeEnd.isAfter(extendedEnd))) {
              extendedEnd = overtimeEnd;
            }
          case ShiftExceptionType.extra:
            break; // handled below: an extra is its own window
        }
      }

      if (suppressed) {
        leaveWindows.add(_Window(start, end, DutyReason.onLeave));
      } else {
        final overtime = extendedEnd != null && !local.isBefore(end);

        windows.add(
          _Window(
            start,
            extendedEnd ?? end,
            overtime ? DutyReason.overtime : DutyReason.scheduled,
          ),
        );
      }
    }
  }

  for (final ex in exceptions) {
    if (ex.type != ShiftExceptionType.extra) continue;
    if (!isMine(ex.ownerType, ex.ownerID)) continue;

    for (final date in dates) {
      if (ex.date != dateKey(date)) continue;

      final start = date.add(Duration(minutes: ex.startMinutes));
      final diff = ex.endMinutes - ex.startMinutes;
      final end = start.add(Duration(minutes: diff <= 0 ? diff + 1440 : diff));

      windows.add(_Window(start, end, DutyReason.extra));
    }
  }

  final running = windows.where((w) => w.contains(local)).toList();

  if (running.isNotEmpty) {
    // The regular shift explains it best, then overtime, then an extra.
    const order = [DutyReason.scheduled, DutyReason.overtime, DutyReason.extra];

    running.sort(
      (a, b) => order.indexOf(a.reason).compareTo(order.indexOf(b.reason)),
    );

    final w = running.first;

    return DutyDecision(
      onDuty: true,
      reason: w.reason,
      windowStart: w.start,
      windowEnd: w.end,
    );
  }

  for (final w in leaveWindows) {
    if (w.contains(local)) {
      return DutyDecision(
        onDuty: false,
        reason: DutyReason.onLeave,
        windowStart: w.start,
        windowEnd: w.end,
      );
    }
  }

  return const DutyDecision(onDuty: false, reason: DutyReason.notScheduled);
}
