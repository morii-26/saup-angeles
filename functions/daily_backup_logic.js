/**
 * Pure rules for the daily automatic backup (see daily_backup.js).
 *
 * No firebase imports, so they can be unit-tested with `node --test`
 * (daily_backup_logic.test.js).
 *
 * Every scope is backed up once a day at 12:00 AM (midnight), Philippine
 * time. The job wakes up every hour and asks "is today's backup due?" per
 * scope, which gives:
 *
 *   - "today" is the shared app clock's date (system/appClock), so a custom
 *     date or time set in the dashboards is respected, like in the other
 *     scheduled jobs;
 *   - the backup is taken in the first hourly check after the app date
 *     changes, i.e. at 12:00 AM; a scope that never had one (a fresh
 *     install, a new station) is backed up at the next check;
 *   - a backup that failed is retried by a later hourly run, so a missed
 *     midnight is made up within the hour;
 *   - two runs can never back up the same scope at once.
 */

const {todayKey} = require("./duty_schedule_logic");

// Hour of the day (Philippine time, by the app clock) from which the day's
// backup is due. 0 = 12:00 AM, midnight.
const BACKUP_HOUR = 0;

// Automatic backups kept per scope. Older automatic ones are deleted after
// each successful run. Manual and pre-restore backups are never touched.
const KEEP_DAILY = 14;

// A failed scope is retried by the next hourly run, not by every attempt.
const RETRY_AFTER_MS = 50 * 60 * 1000;

// A run that started but never reported back is assumed dead after this.
const RUNNING_STALE_MS = 30 * 60 * 1000;

const PH_UTC_OFFSET_MS = 8 * 60 * 60 * 1000;
const HOUR_MS = 60 * 60 * 1000;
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
 * Decides whether a scope's backup should run now.
 *
 * @param {Object} args
 * @param {?Object} args.status The scope's `backup_status` document, or null.
 * @param {number} args.appNowMs What the shared app clock reads now.
 * @param {number} args.realNowMs The real time now (for retry / stale checks).
 * @return {{run: boolean, reason: string, dateKey: string}} `reason` is one
 *     of: due, not_yet, done_today, running, retry_wait. `dateKey` is the
 *     app date (yyyy-MM-dd) the backup counts for.
 */
function decideRun({status, appNowMs, realNowMs}) {
  const dateKey = todayKey(appNowMs);
  const s = status || {};

  if (appHour(appNowMs) < BACKUP_HOUR) {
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
exports.KEEP_DAILY = KEEP_DAILY;
exports.RETRY_AFTER_MS = RETRY_AFTER_MS;
exports.RUNNING_STALE_MS = RUNNING_STALE_MS;
exports.appHour = appHour;
exports.decideRun = decideRun;
exports.pickExpired = pickExpired;
exports.millisOf = millisOf;
