/**
 * Daily automatic backup (Super Admin and Dispatcher dashboards).
 *
 * Wakes up every hour and, for each backup scope, takes the day's backup in
 * the first check after 12:00 AM (midnight, Philippine time), if the day's
 * backup has not been taken yet (rules in daily_backup_logic.js):
 *
 *   Super Admin : ONE system backup, reports + audit logs.
 *   Dispatcher  : ONE backup per station that has a dispatcher, reports only
 *                 (the same scope a dispatcher's "Back Up Now" uses).
 *
 * "The day" is the shared app clock's date (system/appClock, see
 * app_clock.js), so a custom date or time set in the dashboards is respected
 * exactly like in the other scheduled jobs.
 *
 * The backup itself is backup.js takeBackup(): the same NDJSON file, the
 * same `backups` metadata document, so an automatic backup lists, downloads
 * and restores like a manual one. It is labelled "daily" and attributed to
 * "Automatic daily backup".
 *
 * Status for the dashboards: `backup_status/{system | station-<id>}` holds
 * the last attempt, the last success, the last error and whether a run is in
 * progress. Clients may read it (firestore.rules) and never write it.
 *
 * After a successful run the scope keeps its newest KEEP_DAILY automatic
 * backups; older automatic ones are deleted (file and metadata) and audited.
 */

"use strict";

const logger = require("firebase-functions/logger");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {
  getFirestore,
  FieldValue,
  Timestamp,
} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");

const {appNowMs} = require("./app_clock");
const {AuditAction, AuditCategory} = require("./audit");
const {_internals: backup} = require("./backup");
const {
  BACKUP_HOUR,
  KEEP_DAILY,
  decideRun,
  pickExpired,
  millisOf,
} = require("./daily_backup_logic");

const STATUS = "backup_status";
const LABEL = "daily";

// One run backs up every scope in turn inside a single 9 minute invocation,
// so each scope may spend only this long starting new media copies. Copies
// are shared between backups, so what is left over is done by the next day's.
const DAILY_MEDIA_BUDGET_MS = 60 * 1000;

const SYSTEM_CALLER = Object.freeze({
  kind: "system",
  uid: "system",
  name: "Automatic daily backup",
});

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * Every scope that gets a daily backup.
 *
 * @param {Object} db The Firestore instance.
 * @return {Promise<Array<{scope: Object, parts: string[]}>>} The system
 *     scope first, then one per station that has a dispatcher.
 */
async function listTargets(db) {
  const targets = [{
    scope: {scope: "superAdmin", serviceID: ""},
    parts: ["reports", "audits"],
  }];

  const snap = await db.collection("dispatcher")
      .select("serviceID", "assignedAgencyID")
      .get();

  const stations = new Set();

  for (const doc of snap.docs) {
    const d = doc.data();
    const id = clean(d.serviceID) || clean(d.assignedAgencyID);

    if (id !== "") stations.add(id);
  }

  for (const id of [...stations].sort()) {
    targets.push({
      scope: {scope: "dispatcher", serviceID: id},
      parts: ["reports"],
    });
  }

  return targets;
}

/**
 * Writes one audit entry for an automatic action.
 *
 * @param {Object} db The Firestore instance.
 * @param {string} action An AuditAction value.
 * @param {string} backupId The backup the entry is about.
 * @param {Object} metadata Extra details.
 */
async function audit(db, action, backupId, metadata) {
  const ref = db.collection("audit_logs").doc();

  try {
    await ref.create({
      eventId: ref.id,
      action,
      category: AuditCategory.BACKUP,
      actorId: SYSTEM_CALLER.uid,
      actorType: "system",
      authType: "system",
      source: "server",
      targetId: backupId,
      targetType: "backup",
      metadata: {actorName: SYSTEM_CALLER.name, automatic: true, ...metadata},
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (err) {
    // The backup itself succeeded; never fail the run over the log line.
    logger.error("daily backup audit write failed", {
      action,
      err: err.message,
    });
  }
}

/**
 * Deletes this scope's automatic backups beyond the newest KEEP_DAILY.
 *
 * @param {Object} db The Firestore instance.
 * @param {Object} scope {scope, serviceID}.
 * @return {Promise<number>} How many were deleted.
 */
async function prune(db, scope) {
  // Equality filters only: no composite index needed.
  const snap = await db.collection(backup.BACKUPS)
      .where("label", "==", LABEL)
      .where("scope", "==", scope.scope)
      .where("serviceID", "==", scope.serviceID)
      .get();

  const byId = new Map(snap.docs.map((d) => [d.id, d.data()]));

  const expired = pickExpired(
      snap.docs.map((d) => ({
        id: d.id,
        createdAtMs: millisOf(d.get("createdAt")),
      })),
      KEEP_DAILY,
  );

  for (const id of expired) {
    const meta = byId.get(id);

    try {
      await backup.removeBackupFiles(getStorage().bucket(), {...meta, id});
      await db.collection(backup.BACKUPS).doc(id).delete();

      await audit(db, AuditAction.BACKUP_DELETED, id, {
        reason: "retention",
        keep: KEEP_DAILY,
        scope: meta.scope,
        serviceID: meta.serviceID,
        counts: meta.counts || {},
      });
    } catch (err) {
      logger.error("daily backup prune failed", {id, err: err.message});
    }
  }

  // Shared media copies that only the deleted backups needed.
  if (expired.length > 0) {
    await backup.gcMediaPool(db, scope).catch((err) => {
      logger.error("daily backup media cleanup failed", {err: err.message});
    });
  }

  return expired.length;
}

/**
 * Backs up one scope if its backup is due.
 *
 * @param {Object} args
 * @param {Object} args.db The Firestore instance.
 * @param {{scope: Object, parts: string[]}} args.target The scope.
 * @param {number} args.realMs The real time now.
 * @param {number} args.appMs What the app clock reads now.
 * @return {Promise<string>} "backed_up", "failed", or why it was skipped.
 */
async function runTarget({db, target, realMs, appMs}) {
  const {scope, parts} = target;
  const ref = db.collection(STATUS).doc(backup.scopeKey(scope));

  // Claim the run in a transaction, so two overlapping invocations cannot
  // both back up the same scope.
  const claim = await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    const decision = decideRun({
      status: snap.exists ? snap.data() : null,
      appNowMs: appMs,
      realNowMs: realMs,
    });

    if (decision.run) {
      tx.set(ref, {
        scope: scope.scope,
        serviceID: scope.serviceID,
        parts,
        scheduledHour: BACKUP_HOUR,
        keepDaily: KEEP_DAILY,
        runningSince: Timestamp.fromMillis(realMs),
      }, {merge: true});
    }

    return decision;
  });

  if (!claim.run) return claim.reason;

  try {
    const meta = await backup.takeBackup({
      db,
      caller: SYSTEM_CALLER,
      scope,
      parts,
      label: LABEL,
      mediaBudgetMs: DAILY_MEDIA_BUDGET_MS,
    });

    await ref.set({
      lastStatus: "success",
      lastAttemptAt: Timestamp.fromMillis(realMs),
      lastSuccessAt: FieldValue.serverTimestamp(),
      lastSuccessDate: claim.dateKey,
      lastBackupId: meta.id,
      lastCounts: meta.counts,
      lastSizeBytes: meta.sizeBytes,
      lastMedia: meta.media || FieldValue.delete(),
      lastError: FieldValue.delete(),
      runningSince: FieldValue.delete(),
    }, {merge: true});

    await audit(db, AuditAction.BACKUP_CREATED, meta.id, {
      parts,
      counts: meta.counts,
      sizeBytes: meta.sizeBytes,
      scope: scope.scope,
      serviceID: scope.serviceID,
      appDate: claim.dateKey,
    });

    await prune(db, scope);

    return "backed_up";
  } catch (err) {
    logger.error("daily backup failed", {
      scope: backup.scopeKey(scope),
      err: err.message,
    });

    await ref.set({
      lastStatus: "failed",
      lastAttemptAt: Timestamp.fromMillis(realMs),
      lastError: String(err.message || "The backup could not be completed.")
          .slice(0, 300),
      runningSince: FieldValue.delete(),
    }, {merge: true}).catch(() => {});

    return "failed";
  }
}

/**
 * One hourly pass over every scope.
 *
 * @param {Object} db The Firestore instance.
 * @param {number} realMs The real time now.
 * @return {Promise<Object>} How many scopes ended in each state.
 */
async function runDailyBackups(db, realMs) {
  const appMs = await appNowMs(db, realMs);
  const targets = await listTargets(db);
  const tally = {};

  // One at a time: each backup streams a whole collection, and running them
  // together would multiply memory and Firestore reads for no benefit.
  for (const target of targets) {
    const result = await runTarget({db, target, realMs, appMs});

    tally[result] = (tally[result] || 0) + 1;
  }

  logger.info("daily backup pass", {scopes: targets.length, ...tally});

  return tally;
}

exports.dailyBackup = onSchedule(
    {
      region: "asia-southeast1",
      schedule: "0 * * * *",
      timeZone: "Asia/Manila",
      timeoutSeconds: 540,
      memory: "1GiB",
    },
    async (event) => {
      const realMs = event.scheduleTime ?
        Date.parse(event.scheduleTime) : Date.now();

      await runDailyBackups(getFirestore(), realMs);
    },
);

// Exported for tests.
exports.runDailyBackups = runDailyBackups;
exports.listTargets = listTargets;
