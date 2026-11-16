/**
 * Scheduled "unverified for 3 days" alerts (Super Admin).
 *
 * Once a day, looks at every account still waiting in the verification queue
 * (isSetup true and verificationStatus pending) and, for each one created 3
 * days ago or longer, writes ONE notification to `admin_notifications`:
 *
 *   "Account Maria Cruz has been unverified for 3 days. Action required."
 *
 * The notification carries `userId`, so the dashboard can open that account's
 * review dialog directly (see lib/widgets/admin/admin_alerts_bell.dart).
 *
 * Why this is separate from the twice-daily digest (verification_digest.js):
 * the digest is ONE batched reminder about the queue after 24 / 48 hours; this
 * is a per-account escalation at the 3-day mark.
 *
 * One alert per account, ever: the document ID is `unverified_3d_{userId}`
 * and is written with create(), so a rerun (or a retried run) cannot repeat
 * it. The dashboard hides the alert as soon as the account is no longer
 * pending, so a reviewed account drops out of the feed by itself.
 *
 * "Unverified" follows the rest of the app (VerificationStatusEnum.parse):
 * anything that is not approved / rejected counts as pending, and a legacy
 * `isVerified: true` counts as verified.
 */

const {onSchedule} = require("firebase-functions/v2/scheduler");
const {Timestamp, getFirestore} = require("firebase-admin/firestore");
const logger = require("firebase-functions/logger");

const {appNowMs} = require("./app_clock");

const {
  AlertType,
  NOTIFICATIONS_COLLECTION,
  TRIGGER_OPTIONS,
  displayName,
  normaliseStatus,
} = require("./verification_notifications");

// 08:00 Philippine time, so the alerts are waiting when reviewers start.
const SCHEDULE = "0 8 * * *";
const TIME_ZONE = "Asia/Manila";

const THRESHOLD_DAYS = 3;
const DAY_MS = 24 * 60 * 60 * 1000;

// Accounts that never finished setting up are not in the review queue, so
// nobody could act on an alert about them. Set to false to alert on those too.
const REQUIRE_SETUP = true;

// How many notifications are written at the same time.
const WRITE_CONCURRENCY = 25;

// Only the fields needed to name the account and date it.
const USER_FIELDS = [
  "firstName", "middleName", "lastName", "fullName", "displayName", "name",
  "email", "createdAt", "isSetup", "verificationStatus", "isVerified",
];

/**
 * @param {*} value A Firestore Timestamp, or anything else.
 * @return {?number} Epoch milliseconds, or null when it is not a Timestamp.
 */
function toMillis(value) {
  if (value === null || value === undefined) return null;

  // Firestore Timestamp (legacy documents).
  if (typeof value.toMillis === "function") return value.toMillis();

  // int64 epoch milliseconds (current format). Values below 1e11 are epoch
  // seconds.
  const num = typeof value === "string" && value.trim() !== "" ?
    Number(value) : value;
  if (typeof num === "number" && Number.isFinite(num) && num >= 0) {
    return num < 1e11 ? num * 1000 : num;
  }

  return null;
}

/**
 * Whether the account is still waiting for a decision.
 *
 * @param {Object} data A raw `users` document.
 * @return {boolean} True for pending, false for approved or rejected.
 */
function isUnverified(data) {
  if (data.isVerified === true) return false;

  return normaliseStatus(data.verificationStatus) === "pending";
}

/**
 * The accounts that have been unverified for [THRESHOLD_DAYS] or longer.
 * Accounts with no usable `createdAt` are skipped (their age is unknown).
 *
 * @param {Array<{id: string, data: Object}>} users Candidate accounts.
 * @param {number} nowMs The current time, in epoch milliseconds.
 * @return {Array<{userId: string, name: string, days: number,
 *     createdAtMs: number}>} The overdue accounts, oldest first.
 */
function findOverdue(users, nowMs) {
  const cutoff = nowMs - THRESHOLD_DAYS * DAY_MS;
  const overdue = [];

  for (const {id, data} of users) {
    if (!isUnverified(data)) continue;
    if (REQUIRE_SETUP && data.isSetup !== true) continue;

    const createdAtMs = toMillis(data.createdAt);
    if (createdAtMs === null || createdAtMs > cutoff) continue;

    overdue.push({
      userId: id,
      name: displayName(data),
      days: Math.floor((nowMs - createdAtMs) / DAY_MS),
      createdAtMs: createdAtMs,
    });
  }

  return overdue.sort((a, b) => a.createdAtMs - b.createdAtMs);
}

/**
 * @param {string} userId The account's ID.
 * @return {string} The notification's document ID (one per account).
 */
function notificationId(userId) {
  return `unverified_${THRESHOLD_DAYS}d_${userId}`;
}

/**
 * @param {string} name The account holder's display name.
 * @param {number} days How many days the account has been unverified.
 * @return {string} The sentence shown on the dashboard.
 */
function messageFor(name, days) {
  return `Account ${name} has been unverified for ${days} ` +
    `${days === 1 ? "day" : "days"}. Action required.`;
}

/**
 * One run: writes the missing alerts.
 *
 * @param {number} nowMs The run time, in epoch milliseconds.
 * @param {Object} db A Firestore instance (injected so tests can fake it).
 * @return {Promise<{overdue: number, created: number}>} How many accounts
 *     were overdue and how many new alerts were written.
 */
async function runUnverifiedAlerts(nowMs, db) {
  // The same query as the digest, so it needs no composite index. The age
  // check happens in code: the pending set is small.
  const pending = await db.collection("users")
      .where("verificationStatus", "==", "pending")
      .select(...USER_FIELDS)
      .get();

  const overdue = findOverdue(
      pending.docs.map((doc) => ({id: doc.id, data: doc.data()})),
      nowMs,
  );

  let created = 0;

  for (let i = 0; i < overdue.length; i += WRITE_CONCURRENCY) {
    const chunk = overdue.slice(i, i + WRITE_CONCURRENCY);

    const results = await Promise.all(chunk.map(async (account) => {
      const id = notificationId(account.userId);

      try {
        await db.collection(NOTIFICATIONS_COLLECTION).doc(id).create({
          eventId: id,
          type: "verification",
          alertType: AlertType.UNVERIFIED_3_DAYS,
          severity: "warning",
          userId: account.userId,
          userName: account.name,
          daysUnverified: account.days,
          accountCreatedAt: Timestamp.fromMillis(account.createdAtMs),
          message: messageFor(account.name, account.days),
          createdAt: Timestamp.fromMillis(nowMs),
        });

        return true;
      } catch (err) {
        if (err.code === 6) return false; // ALREADY_EXISTS: alerted before.
        throw err;
      }
    }));

    created += results.filter(Boolean).length;
  }

  logger.info("unverified account alerts", {
    pending: pending.size,
    overdue: overdue.length,
    created: created,
  });

  return {overdue: overdue.length, created: created};
}

exports.unverifiedAccountAlerts = onSchedule(
    {
      ...TRIGGER_OPTIONS,
      schedule: SCHEDULE,
      timeZone: TIME_ZONE,
      timeoutSeconds: 120,
    },
    async (event) => {
      const realMs = event.scheduleTime ?
        Date.parse(event.scheduleTime) : Date.now();
      const db = getFirestore();

      // By the shared app clock (a custom date/time set in the dashboard).
      await runUnverifiedAlerts(await appNowMs(db, realMs), db);
    },
);

// Exported for the unit tests.
exports.THRESHOLD_DAYS = THRESHOLD_DAYS;
exports.isUnverified = isUnverified;
exports.findOverdue = findOverdue;
exports.notificationId = notificationId;
exports.messageFor = messageFor;
exports.runUnverifiedAlerts = runUnverifiedAlerts;
