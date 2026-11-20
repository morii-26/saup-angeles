/**
 * Pure rules for the daily automatic backup (see daily_backup.js).
 *
 * No firebase imports, so they can be unit-tested with `node --test`
 * (daily_backup_logic.test.js).
 *
 * Every scope is backed up once a day, Philippine time, at the time its
 * Super Admin / dispatcher chose (default 12:00 AM, midnight) and only while
 * they have not turned automatic backups off. Both settings live on the
 * scope's `backup_status` document (`autoEnabled`, `scheduledHour`,
 * `scheduledMinute`) and are written by the setBackupSchedule callable.
 *
 * The job wakes up every few minutes (CHECK_EVERY_MINUTES) and asks "is
 * today's backup due?" per scope, which gives:
 *
 *   - "today" is the shared app clock's date and time (system/appClock), so
 *     a custom date or time set in the dashboards is respected, like in the
 *     other scheduled jobs;
 *   - the backup is taken in the first check at or after the chosen time,
 *     i.e. within CHECK_EVERY_MINUTES of it; a scope that never had one (a
 *     fresh install, a new station) is backed up at its next check after
 *     that time;
 *   - a scope that turned automatic backups off is skipped;
 *   - a backup that failed is retried by a later run, so a missed time is
 *     made up within the hour;
 *   - two runs can never back up the same scope at once.
 */

const {todayKey} = require("./duty_schedule_logic");

// The time of day (Philippine time, by the app clock) from which the day's
// backup is due when nobody chose one. 0:00 = 12:00 AM, midnight.
const BACKUP_HOUR = 0;
const BACKUP_MINUTE = 0;

// Automatic backups are on until someone turns them off.
const DEFAULT_ENABLED = true;

// How often the scheduled job looks (must match the cron in daily_backup.js).
// The chosen time is therefore met to within this many minutes.
const CHECK_EVERY_MINUTES = 5;

// Automatic backups kept per scope. Older automatic ones are deleted after
// each successful run. Manual and pre-restore backups are never touched.
const KEEP_DAILY = 14;

// A failed scope is retried by the next hourly run, not by every attempt.
const RETRY_AFTER_MS = 50 * 60 * 1000;

// A run that started but never reported back is assumed dead after this.
const RUNNING_STALE_MS = 30 * 60 * 1000;

const PH_UTC_OFFSET_MS = 8 * 60 * 60 * 1000;
const MINUTE_MS = 60 * 1000;
const HOUR_MS = 60 * MINUTE_MS;
const DAY_MS = 24 * HOUR_MS;

/**
 * @param {*} value A Firestore Timestamp, a number of milliseconds, or
 *     anything else.
 * @return {?number} Epoch milliseconds, or null when unreadable.
 */
function millisOf(value) {
  if (value === null || value === undefined) return null;

  if (typeof value.toMillis === "function") {
    const ms = value.toMillis();
    return Number.isFinite(ms) ? ms : null;
  }

  return typeof value === "number" && Number.isFinite(value) ? value : null;
}

/**
 * @param {number} appNowMs The app clock's current instant.
 * @return {number} The hour (0-23) it is in Philippine time.
 */
function appHour(appNowMs) {
  const local = appNowMs + PH_UTC_OFFSET_MS;

  return Math.floor((((local % DAY_MS) + DAY_MS) % DAY_MS) / HOUR_MS);
}

/**
 * @param {number} appNowMs The app clock's current instant.
 * @return {number} The minute of the day (0-1439) it is in Philippine time.
 */
function appMinuteOfDay(appNowMs) {
  const local = appNowMs + PH_UTC_OFFSET_MS;

  return Math.floor((((local % DAY_MS) + DAY_MS) % DAY_MS) / MINUTE_MS);
}

/**
 * @param {*} value Any value.
 * @param {number} max The largest allowed value.
 * @return {boolean} True for a whole number from 0 to [max].
 */
function isWholeUpTo(value, max) {
  return Number.isInteger(value) && value >= 0 && value <= max;
}

/**
 * The schedule a scope's `backup_status` document describes. Anything
 * missing or odd falls back to the defaults, so a scope that never chose
 * anything keeps the original behaviour: on, at 12:00 AM.
 *
 * @param {?Object} status The scope's `backup_status` document, or null.
 * @return {{enabled: boolean, hour: number, minute: number,
 *     minuteOfDay: number}} The schedule.
 */
function scheduleOf(status) {
  const s = status || {};
  const hour = isWholeUpTo(s.scheduledHour, 23) ?
    s.scheduledHour : BACKUP_HOUR;
  const minute = isWholeUpTo(s.scheduledMinute, 59) ?
    s.scheduledMinute : BACKUP_MINUTE;

  return {
    enabled: typeof s.autoEnabled === "boolean" ?
      s.autoEnabled : DEFAULT_ENABLED,
    hour,
    minute,
    minuteOfDay: hour * 60 + minute,
  };
}

/**
 * Checks a schedule change asked for by a client and merges it with what is
 * saved. Any of `enabled`, or `hour` AND `minute` together, may be sent.
 *
 * @param {*} data The callable's `data`.
 * @param {?Object} current The scope's `backup_status` document, or null.
 * @return {{ok: boolean, message: string, value: ?Object,
 *     previous: Object, changed: boolean}} `value` is the new
 *     {enabled, hour, minute}; `message` says what is wrong when not ok.
 */
function parseScheduleChange(data, current) {
  const d = data && typeof data === "object" ? data : {};
  const previous = scheduleOf(current);
  const bad = (message) => ({
    ok: false, message, value: null, previous, changed: false,
  });

  const has = (key) => d[key] !== undefined && d[key] !== null;

  if (!has("enabled") && !has("hour") && !has("minute")) {
    return bad("Nothing to change.");
  }

  let {enabled, hour, minute} = previous;

  if (has("enabled")) {
    if (typeof d.enabled !== "boolean") {
      return bad("Choose whether automatic backups are on or off.");
    }

    enabled = d.enabled;
  }

  if (has("hour") || has("minute")) {
    if (!isWholeUpTo(d.hour, 23) || !isWholeUpTo(d.minute, 59)) {
      return bad("Choose a time of day, for example 2:30 PM.");
    }

    hour = d.hour;
    minute = d.minute;
  }

  const value = {enabled, hour, minute};
  const changed = enabled !== previous.enabled ||
    hour !== previous.hour || minute !== previous.minute;

  return {ok: true, message: "", value, previous, changed};
}

/**
 * Decides whether a scope's backup should run now.
 *
 * @param {Object} args
 * @param {?Object} args.status The scope's `backup_status` document, or null.
 * @param {number} args.appNowMs What the shared app clock reads now.
 * @param {number} args.realNowMs The real time now (for retry / stale checks).
 * @return {{run: boolean, reason: string, dateKey: string}} `reason` is one
 *     of: due, disabled, not_yet, done_today, running, retry_wait.
 *     `dateKey` is the app date (yyyy-MM-dd) the backup counts for.
 */
function decideRun({status, appNowMs, realNowMs}) {
  const dateKey = todayKey(appNowMs);
  const s = status || {};

  const schedule = scheduleOf(s);

  if (!schedule.enabled) {
    return {run: false, reason: "disabled", dateKey};
  }

  if (appMinuteOfDay(appNowMs) < schedule.minuteOfDay) {
    return {run: false, reason: "not_yet", dateKey};
  }

  if (s.lastSuccessDate === dateKey) {
    return {run: false, reason: "done_today", dateKey};
  }

  const runningSince = millisOf(s.runningSince);
  if (runningSince !== null && realNowMs - runningSince < RUNNING_STALE_MS) {
    return {run: false, reason: "running", dateKey};
  }

  const lastAttempt = millisOf(s.lastAttemptAt);
  if (s.lastStatus === "failed" && lastAttempt !== null &&
      realNowMs - lastAttempt < RETRY_AFTER_MS) {
    return {run: false, reason: "retry_wait", dateKey};
  }

  return {run: true, reason: "due", dateKey};
}

/**
 * Which automatic backups to delete so only the newest [keep] remain.
 *
 * @param {Array<{id: string, createdAtMs: ?number}>} records The scope's
 *     automatic backups, any order. Records without a time are kept: nothing
 *     is deleted on a guess.
 * @param {number} keep How many to keep.
 * @return {string[]} Ids to delete, oldest last.
 */
function pickExpired(records, keep = KEEP_DAILY) {
  const dated = records
      .filter((r) => typeof r.createdAtMs === "number")
      .sort((a, b) => b.createdAtMs - a.createdAtMs);

  return dated.slice(Math.max(0, keep)).map((r) => r.id);
}

exports.BACKUP_HOUR = BACKUP_HOUR;
exports.BACKUP_MINUTE = BACKUP_MINUTE;
exports.DEFAULT_ENABLED = DEFAULT_ENABLED;
exports.CHECK_EVERY_MINUTES = CHECK_EVERY_MINUTES;
exports.KEEP_DAILY = KEEP_DAILY;
exports.RETRY_AFTER_MS = RETRY_AFTER_MS;
exports.RUNNING_STALE_MS = RUNNING_STALE_MS;
exports.appHour = appHour;
exports.appMinuteOfDay = appMinuteOfDay;
exports.scheduleOf = scheduleOf;
exports.parseScheduleChange = parseScheduleChange;
exports.decideRun = decideRun;
exports.pickExpired = pickExpired;
exports.millisOf = millisOf;
