/**
 * Applies the duty schedule (`shifts`, `shiftExceptions`) to
 * `responders.isOnDuty`, so a responder drops out of dispatch when their shift
 * ends and comes back when the next one starts. The rules live in
 * duty_schedule_logic.js; this file only reads and writes Firestore.
 *
 *  - applyDutySchedule (scheduled, every 5 minutes) looks at every responder
 *    and applies the schedule wherever it has changed since the last run.
 *  - applyDutyOnRelease (trigger) re-checks ONE responder the moment they are
 *    released from an incident. A shift that ended while they were out on the
 *    incident is applied right then, not up to five minutes later, so nobody
 *    can be dispatched in that gap.
 *
 * Two rules worth knowing (details in planDutyUpdate):
 *  - Going off duty never interrupts an incident: it waits until the
 *    responder is released.
 *  - A dispatcher's manual On Duty / Off Duty switch stays until the
 *    schedule's NEXT change, because only changes are applied.
 *
 * Responders with no shift (their own or their team's) are never touched.
 * Cost: one read per shift, per upcoming exception and per responder on every
 * run, and a write only when something changes.
 */

const {onSchedule} = require("firebase-functions/v2/scheduler");
const {onDocumentUpdated} = require("firebase-functions/v2/firestore");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const logger = require("firebase-functions/logger");

const logic = require("./duty_schedule_logic");
const {appNowMs} = require("./app_clock");

// Same region as the database (see audit_triggers.js).
const REGION = "asia-southeast1";

const DAY_MS = 24 * 60 * 60 * 1000;

// How many responders are written at once at a shift change.
const WRITE_CHUNK = 10;

/**
 * @param {number} nowMs The real instant, in epoch milliseconds.
 * @return {string} Yesterday's date ("yyyy-MM-dd") in the schedule's
 *     timezone: exceptions older than that cannot affect a running shift.
 */
function yesterdayKey(nowMs) {
  const today = logic.parseDateKey(logic.todayKey(nowMs));

  return logic.dateKey(today - DAY_MS);
}

/**
 * @param {Map<string, Array<Object>>} map A map of arrays.
 * @param {string} key The key.
 * @param {Object} value What to add under it.
 */
function push(map, key, value) {
  if (!map.has(key)) map.set(key, []);

  map.get(key).push(value);
}

/**
 * Applies the plan for one responder inside a transaction that re-reads the
 * responder first, so a dispatch that happened a moment ago is respected.
 * @param {FirebaseFirestore.Firestore} db Firestore.
 * @param {FirebaseFirestore.DocumentReference} ref The responder.
 * @param {boolean} onDuty What the schedule says.
 * @param {boolean} hasSchedule Whether the responder has any shift.
 * @param {boolean=} onTeamCase Whether they are on an open case via a team.
 * @return {Promise<?string>} Why something was written, or null for no change.
 */
async function applyPlan(db, ref, onDuty, hasSchedule, onTeamCase = false) {
  return db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);

    if (!snapshot.exists) return null;

    const plan = logic.planDutyUpdate(
        snapshot.data(), onDuty, hasSchedule, onTeamCase);

    if (!plan) return null;

    tx.update(ref, {
      ...plan.set,
      scheduledOnDuty:
        plan.scheduledOnDuty === null ?
          FieldValue.delete() : plan.scheduledOnDuty,
      scheduledOnDutyAt: FieldValue.serverTimestamp(),
    });

    return plan.reason;
  });
}

/**
 * One pass over every responder.
 * @param {FirebaseFirestore.Firestore} db Firestore.
 * @param {number} nowMs The real instant, in epoch milliseconds.
 * @return {Promise<Object>} Counts of what was looked at and changed.
 */
async function runDutySchedule(db, nowMs) {
  const [shiftDocs, exceptionDocs, responderDocs, openResponseDocs] =
    await Promise.all([
      db.collection("shifts").get(),
      db.collection("shiftExceptions")
          .where("date", ">=", yesterdayKey(nowMs)).get(),
      db.collection("responders").get(),
      db.collection("responses")
          .where("status", "in", ["accepted", "dispatched", "onScene"]).get(),
    ]);

  // Everyone on an open case through a team. The onResponseAssigned function
  // locks them (isAvailable: false) without a currentReportID, so the
  // schedule must not mistake that lock for a manual switch-off.
  const onTeamCase = new Set();

  for (const doc of openResponseDocs.docs) {
    const data = doc.data();

    if (logic.clean(data.teamID) === "") continue;

    for (const id of Array.isArray(data.participantIDs) ?
      data.participantIDs : []) {
      if (typeof id === "string" && id !== "") onTeamCase.add(id);
    }
  }

  // Group by owner so each responder only looks at their own and their
  // team's entries.
  const shiftsByOwner = new Map();
  const exceptionsByOwner = new Map();

  for (const doc of shiftDocs.docs) {
    const shift = logic.normalizeShift(doc.data());

    if (shift) {
      push(shiftsByOwner, `${shift.ownerType}:${shift.ownerID}`, shift);
    }
  }

  for (const doc of exceptionDocs.docs) {
    const exception = logic.normalizeException(doc.data());

    if (exception) {
      push(
          exceptionsByOwner,
          `${exception.ownerType}:${exception.ownerID}`,
          exception,
      );
    }
  }

  const pending = [];

  for (const doc of responderDocs.docs) {
    const data = doc.data();

    if (!logic.isScheduleManaged(data)) continue;

    const teamId = logic.clean(data.teamID);
    const keys = [`responder:${doc.id}`];

    if (teamId !== "") keys.push(`team:${teamId}`);

    const shifts = keys.flatMap((k) => shiftsByOwner.get(k) || []);
    const exceptions = keys.flatMap((k) => exceptionsByOwner.get(k) || []);
    const hasSchedule = shifts.length > 0;

    const decision = logic.evaluateDuty({
      nowMs,
      responderId: doc.id,
      teamId,
      shifts,
      exceptions,
    });

    // Cheap check first: no transaction for the (many) responders whose
    // state has not changed.
    const teamCase = onTeamCase.has(doc.id);

    if (logic.planDutyUpdate(data, decision.onDuty, hasSchedule, teamCase)) {
      pending.push({
        ref: doc.ref,
        onDuty: decision.onDuty,
        hasSchedule,
        teamCase,
      });
    }
  }

  const changed = {};

  for (let i = 0; i < pending.length; i += WRITE_CHUNK) {
    const chunk = pending.slice(i, i + WRITE_CHUNK);
    const reasons = await Promise.all(
        chunk.map((p) => applyPlan(
            db, p.ref, p.onDuty, p.hasSchedule, p.teamCase)),
    );

    for (const reason of reasons) {
      if (reason) changed[reason] = (changed[reason] || 0) + 1;
    }
  }

  return {
    responders: responderDocs.size,
    shifts: shiftDocs.size,
    exceptions: exceptionDocs.size,
    changed,
  };
}

/**
 * Re-checks one responder against the schedule right now.
 * @param {FirebaseFirestore.Firestore} db Firestore.
 * @param {string} responderId The responder's document id.
 * @param {Object} data Their document data.
 * @param {number} nowMs The real instant, in epoch milliseconds.
 * @return {Promise<?string>} Why something was written, or null.
 */
async function applyDutyForResponder(db, responderId, data, nowMs) {
  const teamId = logic.clean(data.teamID);
  const ownerIds = [responderId];

  if (teamId !== "") ownerIds.push(teamId);

  const [shiftDocs, exceptionDocs] = await Promise.all([
    db.collection("shifts").where("ownerID", "in", ownerIds).get(),
    db.collection("shiftExceptions").where("ownerID", "in", ownerIds).get(),
  ]);

  const since = yesterdayKey(nowMs);
  const shifts = shiftDocs.docs
      .map((d) => logic.normalizeShift(d.data()))
      .filter((s) => s !== null);
  const exceptions = exceptionDocs.docs
      .map((d) => logic.normalizeException(d.data()))
      .filter((e) => e !== null && e.date >= since);

  const decision = logic.evaluateDuty({
    nowMs,
    responderId,
    teamId,
    shifts,
    exceptions,
  });

  return applyPlan(
      db,
      db.collection("responders").doc(responderId),
      decision.onDuty,
      shifts.length > 0,
  );
}

exports.applyDutySchedule = onSchedule(
    {
      region: REGION,
      schedule: "every 5 minutes",
      timeZone: "Asia/Manila",
    },
    async () => {
      // By the shared app clock, so the schedule follows a custom date/time
      // set in the dashboard (real time otherwise).
      const db = getFirestore();
      const result = await runDutySchedule(db, await appNowMs(db));

      logger.info("Duty schedule applied", result);
    },
);

exports.applyDutyOnRelease = onDocumentUpdated(
    {region: REGION, document: "responders/{responderId}"},
    async (event) => {
      if (!event.data) return;

      const before = event.data.before.data() || {};
      const after = event.data.after.data() || {};

      // Only the moment a responder is released: locked -> free.
      if (before.isAvailable !== false || after.isAvailable === false) return;

      if (!logic.isScheduleManaged(after)) return;

      const db = getFirestore();
      const reason = await applyDutyForResponder(
          db,
          event.params.responderId,
          after,
          await appNowMs(db),
      );

      if (reason) {
        logger.info("Duty schedule applied on release", {
          responderId: event.params.responderId,
          reason,
        });
      }
    },
);

exports.runDutySchedule = runDutySchedule;
