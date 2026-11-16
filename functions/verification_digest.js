/**
 * Scheduled stale-account digest (Task 2).
 *
 * Twice a day, looks at every account waiting in the verification queue
 * (isSetup true and verificationStatus pending). Accounts that have waited
 * more than 24 hours are rolled into ONE batched notification in
 * `admin_notifications`, so reviewers get a single reminder instead of one
 * per account. If any account has waited more than 48 hours the digest is
 * escalated (severity "critical", overdue count, who has waited longest).
 *
 * Alert fatigue: a digest is skipped when it would only repeat the previous
 * one (same accounts, sent less than 24 hours ago). Critical digests are
 * never skipped, so an overdue account keeps coming back until it is reviewed.
 *
 * "Waiting since" is `users.verificationSubmittedAt`, stamped by
 * notifyVerificationArrival. Accounts that were already pending before that
 * trigger existed have no stamp and fall back to `createdAt` (account
 * creation), which can overstate their wait.
 */

const {onSchedule} = require("firebase-functions/v2/scheduler");
const {Timestamp, getFirestore} = require("firebase-admin/firestore");
const logger = require("firebase-functions/logger");

const {appNowMs} = require("./app_clock");

const {
  AlertType,
  NOTIFICATIONS_COLLECTION,
  SUBMITTED_AT_FIELD,
  TRIGGER_OPTIONS,
  displayName,
} = require("./verification_notifications");

// 08:00 and 20:00 Philippine time, i.e. every 12 hours at fixed times so the
// morning digest is waiting when reviewers start. Cron: minute hour * * *.
const DIGEST_SCHEDULE = "0 8,20 * * *";
const DIGEST_TIME_ZONE = "Asia/Manila";

const STALE_AFTER_HOURS = 24;
const CRITICAL_AFTER_HOURS = 48;
const REMINDER_EVERY_HOURS = 24;

const HOUR_MS = 60 * 60 * 1000;

// Only the fields needed to name the account and date its wait.
const USER_FIELDS = [
  "firstName", "middleName", "lastName", "fullName", "displayName", "name",
  "email", "createdAt", SUBMITTED_AT_FIELD,
];

/**
 * @param {*} value A Firestore Timestamp, or anything else.
 * @return {?number} Epoch milliseconds, or null when it is not a Timestamp.
 */
function toMillis(value) {
  return value && typeof value.toMillis === "function" ?
    value.toMillis() : null;
}

/**
 * When the account started waiting: the stamped submission time, or for
 * accounts that predate the stamp, the account's creation time.
 *
 * @param {Object} data A raw `users` document.
 * @return {?number} Epoch milliseconds, or null when neither exists.
 */
function waitingSinceMs(data) {
  const submitted = toMillis(data[SUBMITTED_AT_FIELD]);

  return submitted !== null ? submitted : toMillis(data.createdAt);
}

/**
 * Sorts the pending accounts into "waiting", "stale" (over 24 hours) and
 * "critical" (over 48 hours).
 *
 * @param {Array<{id: string, data: Object}>} users The pending accounts.
 * @param {number} nowMs The current time, in epoch milliseconds.
 * @return {Object} Counts, the longest-waiting account, and how many
 *     accounts had no usable date and were left out.
 */
function summarise(users, nowMs) {
  const waiting = [];
  let undated = 0;

  for (const user of users) {
    const since = waitingSinceMs(user.data);

    if (since === null) {
      undated++;
      continue;
    }

    waiting.push({
      userId: user.id,
      name: displayName(user.data),
      hours: Math.max(0, (nowMs - since) / HOUR_MS),
    });
  }

  waiting.sort((a, b) => b.hours - a.hours);

  const stale = waiting.filter((w) => w.hours > STALE_AFTER_HOURS);
  const critical = stale.filter((w) => w.hours > CRITICAL_AFTER_HOURS);

  return {
    pendingCount: waiting.length,
    staleCount: stale.length,
    criticalCount: critical.length,
    oldest: stale.length > 0 ? stale[0] : null,
    undated: undated,
  };
}

/**
 * "26 hours" below two days, "2 days" from then on.
 *
 * @param {number} hours A waiting time in hours.
 * @return {string} A short label.
 */
function waitingLabel(hours) {
  if (hours >= 48) return `${Math.floor(hours / 24)} days`;

  const whole = Math.floor(hours);

  return `${whole} ${whole === 1 ? "hour" : "hours"}`;
}

/**
 * The sentence shown on the dashboard, e.g. "5 accounts waiting for
 * verification, oldest is 2 days. 2 overdue (over 48 hours)."
 *
 * @param {Object} summary The result of summarise().
 * @return {string} The message.
 */
function digestMessage(summary) {
  const n = summary.staleCount;
  const accounts = n === 1 ? "account" : "accounts";

  let message = `${n} ${accounts} waiting for verification, ` +
    `oldest is ${waitingLabel(summary.oldest.hours)}.`;

  if (summary.criticalCount > 0) {
    message += ` ${summary.criticalCount} overdue ` +
      `(over ${CRITICAL_AFTER_HOURS} hours).`;
  }

  return message;
}

/**
 * Whether this digest is worth sending, given the previous one.
 *
 * @param {Object} summary The result of summarise().
 * @param {?Object} previous The latest earlier digest document, if any.
 * @param {number} nowMs The current time, in epoch milliseconds.
 * @return {boolean} True to send it.
 */
function shouldSend(summary, previous, nowMs) {
  if (summary.staleCount === 0) return false;
  if (!previous) return true;

  // Overdue accounts are never silenced.
  if (summary.criticalCount > 0) return true;

  // Something changed since the last one.
  if (previous.staleCount !== summary.staleCount) return true;
  if (previous.oldestUserId !== summary.oldest.userId) return true;

  // Otherwise repeat it at most once a day.
  const sentAt = toMillis(previous.createdAt);

  return sentAt === null || nowMs - sentAt >= REMINDER_EVERY_HOURS * HOUR_MS;
}

/**
 * One run of the digest.
 *
 * @param {number} nowMs The run time, in epoch milliseconds.
 * @param {Object} db A Firestore instance (injected so tests can fake it).
 * @return {Promise<?string>} The new notification's ID, or null when no digest
 *     was needed.
 */
async function runDigest(nowMs, db) {
  const pending = await db.collection("users")
      .where("isSetup", "==", true)
      .where("verificationStatus", "==", "pending")
      .select(...USER_FIELDS)
      .get();

  const summary = summarise(
      pending.docs.map((doc) => ({id: doc.id, data: doc.data()})),
      nowMs,
  );

  if (summary.undated > 0) {
    logger.warn("pending accounts without a date were left out", {
      count: summary.undated,
    });
  }

  if (summary.staleCount === 0) {
    logger.info("no stale accounts", {pending: summary.pendingCount});
    return null;
  }

  // The latest digest is somewhere among the newest notifications. Reading a
  // few newest and picking it out avoids a composite index.
  const recent = await db.collection(NOTIFICATIONS_COLLECTION)
      .orderBy("createdAt", "desc")
      .limit(25)
      .get();

  const previous = recent.docs
      .map((doc) => doc.data())
      .find((data) => data.alertType === AlertType.STALE_DIGEST) || null;

  if (!shouldSend(summary, previous, nowMs)) {
    logger.info("digest skipped: nothing new since the last one", {
      stale: summary.staleCount,
    });
    return null;
  }

  // One document per scheduled run, so a retried run cannot send it twice.
  const id = `stale_digest_${new Date(nowMs).toISOString()
      .replace(/[:.]/g, "-")}`;

  try {
    await db.collection(NOTIFICATIONS_COLLECTION).doc(id).create({
      eventId: id,
      type: "verification",
      alertType: AlertType.STALE_DIGEST,
      severity: summary.criticalCount > 0 ? "critical" : "warning",
      pendingCount: summary.pendingCount,
      staleCount: summary.staleCount,
      criticalCount: summary.criticalCount,
      oldestWaitingHours: Math.floor(summary.oldest.hours),
      oldestUserId: summary.oldest.userId,
      oldestUserName: summary.oldest.name,
      message: digestMessage(summary),
      createdAt: Timestamp.fromMillis(nowMs),
    });
  } catch (err) {
    if (err.code === 6) return null; // ALREADY_EXISTS: a retried run.
    throw err;
  }

  logger.info("digest sent", {
    stale: summary.staleCount,
    critical: summary.criticalCount,
  });

  return id;
}

exports.staleVerificationDigest = onSchedule(
    {
      ...TRIGGER_OPTIONS,
      schedule: DIGEST_SCHEDULE,
      timeZone: DIGEST_TIME_ZONE,
      timeoutSeconds: 120,
    },
    async (event) => {
      const realMs = event.scheduleTime ?
        Date.parse(event.scheduleTime) : Date.now();
      const db = getFirestore();

      // By the shared app clock (a custom date/time set in the dashboard).
      await runDigest(await appNowMs(db, realMs), db);
    },
);

// Exported for the unit tests.
exports.summarise = summarise;
exports.shouldSend = shouldSend;
exports.digestMessage = digestMessage;
exports.waitingLabel = waitingLabel;
exports.runDigest = runDigest;
