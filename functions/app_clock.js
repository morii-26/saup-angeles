/**
 * The shared "app clock" for the dashboards (system/appClock).
 *
 * A Super Admin can set a custom date and time in the web dashboard. The
 * scheduled functions that decide things by the calendar (duty schedule,
 * unverified-account alerts, the stale-verification digest) read it here, so
 * they agree with what the dashboards show.
 *
 * Only calendar logic uses this. Anything that guards security or compares
 * with times written by Firebase itself keeps using the real clock (Date.now
 * or FieldValue.serverTimestamp): sign-in checks, lockouts, login-code
 * lifetimes, suspensions, and the Super Admin handover wait.
 *
 * Document fields (written by the web app, see firestore.rules):
 *   mode      "network" (real time) or "custom"
 *   offsetMs  custom time minus real time, for a custom clock that runs
 *   frozenAtMs  when a number, a custom clock stopped at that instant
 */

const logger = require("firebase-functions/logger");

const CLOCK_PATH = "system/appClock";

/**
 * @param {Object|null|undefined} settings The system/appClock data.
 * @param {number} realMs A real instant, in epoch milliseconds.
 * @return {number} What the app clock reads at that real instant.
 */
function applyClock(settings, realMs) {
  if (!settings || settings.mode !== "custom") return realMs;

  if (typeof settings.frozenAtMs === "number") return settings.frozenAtMs;

  const offset = typeof settings.offsetMs === "number" ? settings.offsetMs : 0;

  return realMs + offset;
}

/**
 * @param {FirebaseFirestore.Firestore} db The database.
 * @param {number} [realMs] The real instant to convert (default: now).
 * @return {Promise<number>} "Now" by the shared app clock. Any problem
 *     reading it means real time, so a broken setting never stops a job.
 */
async function appNowMs(db, realMs = Date.now()) {
  try {
    const snap = await db.doc(CLOCK_PATH).get();

    return applyClock(snap.exists ? snap.data() : null, realMs);
  } catch (error) {
    logger.warn("Could not read the app clock; using real time.", {
      message: error && error.message,
    });

    return realMs;
  }
}

module.exports = {CLOCK_PATH, applyClock, appNowMs};
