/**
 * Pure duty-schedule logic (no Firebase): is a responder supposed to be
 * working right now, and what should happen to `responders.isOnDuty` because
 * of it?
 *
 * `evaluateDuty` is a line-for-line port of evaluateDuty in the dashboard
 * (lib/utils/duty_schedule.dart). Keep the two in step: the Schedule tab's
 * "On Duty Now" list and the scheduled Cloud Function must give the same
 * answer.
 *
 * Wall-clock values (shift times, exception dates) are in the schedule's
 * timezone, which is the Philippines' fixed UTC+8 (no daylight saving). They
 * are handled here as "naive" epoch milliseconds: the real instant plus the
 * offset, read with the getUTC* functions.
 */

const PH_UTC_OFFSET_MINUTES = 8 * 60;

const MINUTE_MS = 60 * 1000;
const DAY_MS = 24 * 60 * MINUTE_MS;

const OWNER_TYPES = ["team", "responder"];
const PATTERNS = ["weekly", "cycle"];
const MIN_CYCLE_DAYS = 2;
const MAX_CYCLE_DAYS = 31;
const EXCEPTION_TYPES = ["leave", "swap", "extra", "overtime"];

const CLOCK_PATTERN = /^([01]\d|2[0-3]):([0-5]\d)$/;
const DATE_PATTERN = /^(\d{4})-(\d{2})-(\d{2})$/;

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * @param {*} value A "HH:mm" 24-hour time.
 * @return {?number} Minutes after midnight, or null when it is not valid.
 */
function parseClockMinutes(value) {
  const match = CLOCK_PATTERN.exec(clean(value));

  if (!match) return null;

  return Number(match[1]) * 60 + Number(match[2]);
}

/**
 * @param {*} value A "yyyy-MM-dd" date.
 * @return {?number} That date at 00:00 as naive epoch milliseconds, or null
 *     when it is not a real date (2026-02-31 is rejected).
 */
function parseDateKey(value) {
  const match = DATE_PATTERN.exec(clean(value));

  if (!match) return null;

  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  const ms = Date.UTC(year, month - 1, day);
  const date = new Date(ms);

  if (date.getUTCFullYear() !== year ||
      date.getUTCMonth() !== month - 1 ||
      date.getUTCDate() !== day) {
    return null;
  }

  return ms;
}

/**
 * @param {number} dayMs A date as naive epoch milliseconds.
 * @return {string} "yyyy-MM-dd".
 */
function dateKey(dayMs) {
  return new Date(dayMs).toISOString().slice(0, 10);
}

/**
 * @param {number} dayMs A date as naive epoch milliseconds.
 * @return {number} 1 (Monday) to 7 (Sunday), like Dart's DateTime.weekday.
 */
function weekdayOf(dayMs) {
  return ((new Date(dayMs).getUTCDay() + 6) % 7) + 1;
}

/**
 * @param {number} nowMs A real instant, in epoch milliseconds.
 * @param {number=} offsetMinutes The schedule's UTC offset.
 * @return {string} Today's date ("yyyy-MM-dd") in the schedule's timezone.
 */
function todayKey(nowMs, offsetMinutes = PH_UTC_OFFSET_MINUTES) {
  const local = nowMs + offsetMinutes * MINUTE_MS;

  return dateKey(Math.floor(local / DAY_MS) * DAY_MS);
}

/**
 * @param {*} raw A list of day numbers.
 * @param {number} max The largest valid day.
 * @return {Array<number>} The valid days (1 to max), unique and sorted.
 */
function sortedUniqueDays(raw, max) {
  return [...new Set(
      (Array.isArray(raw) ? raw : [])
          .filter((d) => typeof d === "number")
          .map((d) => Math.trunc(d))
          .filter((d) => d >= 1 && d <= max),
  )].sort((a, b) => a - b);
}

/**
 * Reads a `shifts` document. Malformed ones are skipped (null), exactly like
 * ShiftModel.fromMap throwing in the dashboard.
 * @param {Object} data The document data.
 * @return {?Object} The shift, or null.
 */
function normalizeShift(data) {
  const ownerType = clean(data.ownerType);
  const ownerID = clean(data.ownerID);
  const startMinutes = parseClockMinutes(data.startTime);
  const endMinutes = parseClockMinutes(data.endTime);

  if (!OWNER_TYPES.includes(ownerType) || ownerID === "" ||
      startMinutes === null || endMinutes === null) {
    return null;
  }

  // No pattern = a weekly shift made before cycles existed.
  const rawPattern = clean(data.pattern);
  const pattern = rawPattern === "" ? "weekly" : rawPattern;

  if (!PATTERNS.includes(pattern)) return null;

  let days = [];
  let cycleLengthDays = 0;
  let cycleWorkDays = [];
  let cycleStartMs = null;

  if (pattern === "cycle") {
    cycleLengthDays = typeof data.cycleLengthDays === "number" ?
      Math.trunc(data.cycleLengthDays) : 0;
    cycleWorkDays = sortedUniqueDays(data.cycleWorkDays, cycleLengthDays);
    cycleStartMs = parseDateKey(data.cycleStartDate);

    if (cycleLengthDays < MIN_CYCLE_DAYS ||
        cycleLengthDays > MAX_CYCLE_DAYS ||
        cycleWorkDays.length === 0 ||
        cycleStartMs === null) {
      return null;
    }
  } else {
    days = sortedUniqueDays(data.daysOfWeek, 7);

    if (days.length === 0) return null;
  }

  const diff = endMinutes - startMinutes;

  return {
    ownerType,
    ownerID,
    pattern,
    daysOfWeek: days,
    cycleLengthDays,
    cycleWorkDays,
    cycleStartMs,
    startMinutes,
    endMinutes,
    durationMinutes: diff <= 0 ? diff + 1440 : diff,
    effectiveFrom: clean(data.effectiveFrom),
    effectiveUntil: clean(data.effectiveUntil),
  };
}

/**
 * Reads a `shiftExceptions` document. Malformed ones are skipped (null),
 * exactly like ShiftExceptionModel.fromMap throwing in the dashboard.
 * @param {Object} data The document data.
 * @return {?Object} The exception, or null.
 */
function normalizeException(data) {
  const ownerType = clean(data.ownerType);
  const ownerID = clean(data.ownerID);
  const type = clean(data.type);
  const date = clean(data.date);

  if (!OWNER_TYPES.includes(ownerType) || ownerID === "" ||
      !EXCEPTION_TYPES.includes(type) || parseDateKey(date) === null) {
    return null;
  }

  const startMinutes = parseClockMinutes(data.startTime);
  const endMinutes = parseClockMinutes(data.endTime);

  if ((type === "extra" && (startMinutes === null || endMinutes === null)) ||
      (type === "overtime" && endMinutes === null)) {
    return null;
  }

  return {
    ownerType,
    ownerID,
    type,
    date,
    startMinutes: startMinutes === null ? 0 : startMinutes,
    endMinutes: endMinutes === null ? 0 : endMinutes,
  };
}

/**
 * Whether a shift starts on a date: one of its weekdays (weekly) or work days
 * (cycle), inside its range. A cycle never runs before its start date.
 * @param {Object} shift A normalized shift.
 * @param {number} dayMs The date, as naive epoch milliseconds.
 * @return {boolean} True when a shift starts that day.
 */
function shiftRunsOn(shift, dayMs) {
  const key = dateKey(dayMs);

  if (shift.effectiveFrom !== "" && key < shift.effectiveFrom) return false;
  if (shift.effectiveUntil !== "" && key > shift.effectiveUntil) return false;

  if (shift.pattern === "cycle") {
    const diff = Math.round((dayMs - shift.cycleStartMs) / DAY_MS);

    if (diff < 0) return false;

    return shift.cycleWorkDays.includes((diff % shift.cycleLengthDays) + 1);
  }

  return shift.daysOfWeek.includes(weekdayOf(dayMs));
}

const REASON_ORDER = ["scheduled", "overtime", "extra"];

/**
 * Is this responder supposed to be working at `nowMs`?
 *
 * `shifts` and `exceptions` may be the whole station's: only the ones that
 * belong to this responder or their team count. Shifts are at most 24 hours,
 * so only shifts that started today or yesterday can be running now.
 *
 * @param {Object} args
 * @param {number} args.nowMs The real instant, in epoch milliseconds.
 * @param {string} args.responderId The responder's document id.
 * @param {string=} args.teamId Their team's id, "" for none.
 * @param {Array<Object>} args.shifts Normalized shifts.
 * @param {Array<Object>} args.exceptions Normalized exceptions.
 * @param {number=} args.utcOffsetMinutes The schedule's UTC offset.
 * @return {{onDuty: boolean, reason: string, windowStart: ?number,
 *     windowEnd: ?number}} The answer and why. `reason` is one of
 *     scheduled, overtime, extra, onLeave, notScheduled.
 */
function evaluateDuty({
  nowMs,
  responderId,
  teamId = "",
  shifts,
  exceptions,
  utcOffsetMinutes = PH_UTC_OFFSET_MINUTES,
}) {
  const local = nowMs + utcOffsetMinutes * MINUTE_MS;
  const today = Math.floor(local / DAY_MS) * DAY_MS;
  const dates = [today - DAY_MS, today];

  const isMine = (type, id) =>
    (type === "responder" && id === responderId) ||
    (type === "team" && teamId !== "" && id === teamId);

  const windows = [];
  const leaveWindows = [];

  for (const shift of shifts) {
    if (!isMine(shift.ownerType, shift.ownerID)) continue;

    for (const date of dates) {
      if (!shiftRunsOn(shift, date)) continue;

      const start = date + shift.startMinutes * MINUTE_MS;
      const end = start + shift.durationMinutes * MINUTE_MS;
      const key = dateKey(date);

      let suppressed = false;
      let extendedEnd = null;

      for (const ex of exceptions) {
        if (ex.date !== key) continue;

        const applies =
          (ex.ownerType === "responder" && ex.ownerID === responderId) ||
          (ex.ownerType === shift.ownerType && ex.ownerID === shift.ownerID);

        if (!applies) continue;

        if (ex.type === "leave" || ex.type === "swap") {
          suppressed = true;
        } else if (ex.type === "overtime") {
          // The first time after the shift starts that the clock reads the
          // overtime end time. It can only extend the shift.
          let overtimeEnd = date + ex.endMinutes * MINUTE_MS;

          while (overtimeEnd <= start) overtimeEnd += DAY_MS;

          if (overtimeEnd > end &&
              (extendedEnd === null || overtimeEnd > extendedEnd)) {
            extendedEnd = overtimeEnd;
          }
        }
        // An extra is its own window, handled below.
      }

      if (suppressed) {
        leaveWindows.push({start, end, reason: "onLeave"});
      } else {
        const overtime = extendedEnd !== null && local >= end;

        windows.push({
          start,
          end: extendedEnd === null ? end : extendedEnd,
          reason: overtime ? "overtime" : "scheduled",
        });
      }
    }
  }

  for (const ex of exceptions) {
    if (ex.type !== "extra") continue;
    if (!isMine(ex.ownerType, ex.ownerID)) continue;

    for (const date of dates) {
      if (ex.date !== dateKey(date)) continue;

      const start = date + ex.startMinutes * MINUTE_MS;
      const diff = ex.endMinutes - ex.startMinutes;
      const end = start + (diff <= 0 ? diff + 1440 : diff) * MINUTE_MS;

      windows.push({start, end, reason: "extra"});
    }
  }

  const contains = (w) => local >= w.start && local < w.end;
  const running = windows.filter(contains);

  if (running.length > 0) {
    // The regular shift explains it best, then overtime, then an extra.
    running.sort((a, b) =>
      REASON_ORDER.indexOf(a.reason) - REASON_ORDER.indexOf(b.reason));

    const w = running[0];

    return {
      onDuty: true,
      reason: w.reason,
      windowStart: w.start,
      windowEnd: w.end,
    };
  }

  for (const w of leaveWindows) {
    if (contains(w)) {
      return {
        onDuty: false,
        reason: "onLeave",
        windowStart: w.start,
        windowEnd: w.end,
      };
    }
  }

  return {
    onDuty: false,
    reason: "notScheduled",
    windowStart: null,
    windowEnd: null,
  };
}

/**
 * Every active responder profile can be scheduled: login accounts, profiles
 * without a login, and partner officers (who can only have personal shifts,
 * since they are not on teams). Deactivated accounts are not in rotation.
 * @param {Object} data A responder document.
 * @return {boolean} True when the schedule may manage this responder.
 */
function isScheduleManaged(data) {
  return data.isActive !== false;
}

/**
 * Decides what the schedule should write to a responder, if anything.
 *
 * The schedule is applied only when it CHANGES (`scheduledOnDuty` remembers
 * the last state it applied), not every run. So a dispatcher's manual On Duty
 * / Off Duty switch stays in place until the schedule's next change, instead
 * of being undone within five minutes.
 *
 * Going off duty never interrupts an incident: while the responder is out on
 * one, nothing is written and the change stays pending (`scheduledOnDuty`
 * still holds the old state). It is applied on the first run after the
 * responder is released.
 *
 * A responder with no shift (own or team) is on manual control only. One who
 * was managed before and lost every shift is put back on duty, so that
 * deleting a schedule never strands someone off duty.
 *
 * @param {Object} data The responder's document data right now.
 * @param {boolean} onDuty What evaluateDuty says.
 * @param {boolean} hasSchedule Whether the responder, or their team, has at
 *     least one shift.
 * @param {boolean=} onTeamCase True when the responder is on an open case
 *     through a team (a team member or sub leader). The onResponseAssigned
 *     function locks them with isAvailable: false but does not set
 *     currentReportID, so the lock alone would look like a manual switch-off.
 * @return {?{set: Object, scheduledOnDuty: ?boolean, reason: string}} The
 *     fields to write (`scheduledOnDuty` null = delete the field), or null for
 *     no change.
 */
function planDutyUpdate(data, onDuty, hasSchedule, onTeamCase = false) {
  if (!isScheduleManaged(data)) return null;

  const onIncident =
    data.isAvailable === false &&
    (clean(data.currentReportID) !== "" || onTeamCase === true);
  const last =
    typeof data.scheduledOnDuty === "boolean" ? data.scheduledOnDuty : null;
  const dutyNow = data.isOnDuty !== false;

  // Switching someone ON also clears a pre-isOnDuty switch-off that was
  // stored as isAvailable: false with no incident (see the dashboard's
  // setResponderDuty). Never touches the lock of a responder on an incident.
  const freeingLock = !onIncident && data.isAvailable === false;

  if (!hasSchedule) {
    if (last === null) return null;

    const set = {};

    if (!dutyNow) set.isOnDuty = true;
    if (freeingLock) set.isAvailable = true;

    return {set, scheduledOnDuty: null, reason: "schedule-removed"};
  }

  if (last === onDuty) return null;

  if (!onDuty && onIncident) return null;

  const set = {};

  if (dutyNow !== onDuty) set.isOnDuty = onDuty;
  if (onDuty && freeingLock) set.isAvailable = true;

  return {
    set,
    scheduledOnDuty: onDuty,
    reason: onDuty ? "shift-started" : "shift-ended",
  };
}

module.exports = {
  PH_UTC_OFFSET_MINUTES,
  clean,
  dateKey,
  evaluateDuty,
  isScheduleManaged,
  normalizeException,
  normalizeShift,
  parseClockMinutes,
  parseDateKey,
  planDutyUpdate,
  todayKey,
};
