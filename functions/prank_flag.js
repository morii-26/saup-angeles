/**
 * setReportPrankFlag: a dispatcher flags (or un-flags) a report as a prank,
 * and the reporter's strikes are enforced.
 *
 * Why a Cloud Function and not client-side writes:
 *  - firestore.rules gives dispatchers no write access to `users`.
 *  - Revoking a login (revokeRefreshTokens / disabling the Auth user) needs
 *    the Admin SDK.
 *  - Strike counting must not be forgeable or racy. Everything below runs in
 *    one transaction, and a browser can never write `isPrank` itself (see
 *    the `reports` rule in firestore.rules).
 *
 * Strike rules (identical to the mobile app). There is ONE counter,
 * users/{uid}.prankStrikes; it goes up by 1 when a report is flagged and
 * down by 1 (never below 0) when a flag is removed:
 *   1 prank   -> online reporting suspended for 3 days
 *   2 pranks  -> online reporting suspended for 14 days
 *   3 pranks  -> online reporting suspended for 30 days
 *   4+ pranks -> online reporting banned
 *   The account itself is never deactivated: only reporting is blocked, the
 *   person can still call emergency services. The mobile trigger writes
 *   `prankStrikes`, `reportingBanned` and `reportingSuspendedUntil` (ms since
 *   epoch, or null) (see MOBILE_TRIGGER_OWNS_STRIKES); this function works
 *   out the same new count to report the resulting tier to the dashboard.
 *   Accounts locked by the OLD rule (isDeactivated + deactivationReason ==
 *   "prank_reports") are unlocked the next time one of their flags changes.
 *
 * Appeals: a Super Admin lifts a restriction with a client update that
 *   resets `prankStrikes` (deleted), `reportingBanned` and
 *   `reportingSuspendedUntil` and stamps `prankStrikeResetAt` (see
 *   firestore.rules). The next flag then starts again at strike 1. The
 *   Firebase Auth account is never disabled, so a client-side lift needs no
 *   Auth change.
 *
 * Caller scope: a Super Admin, or a dispatcher whose station is the report's
 *   primary station or has a `responses/{reportId}_{service}` on it.
 */

const logger = require("firebase-functions/logger");
const {adminHasPrivilege} = require("./admin_privileges");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const {AuditAction, AuditCategory} = require("./audit");

// Strike n (1-based) -> days of suspended reporting (strike 1 = 3 days,
// 2 = 14 days, 3 = 30 days). BAN_AT strikes or more is a permanent reporting
// ban. Must match the mobile app.
const SUSPENSION_DAYS = [3, 14, 30];
const BAN_AT = 4;
const DAY_MS = 86400000;

// The mobile app's `onPrankFlagChange` trigger fires on EVERY change of
// reports.isPrank (including the ones this function makes) and then adds or
// removes one strike and writes `prankStrikes`, `reportingBanned` and
// `reportingSuspendedUntil` itself. While that trigger is deployed in this
// Firebase project it must be the only writer of those three fields, or each
// flag would be counted twice. Set this to false ONLY if the trigger is not
// deployed, and this function will write them instead.
const MOBILE_TRIGGER_OWNS_STRIKES = true;

// Reason the OLD version of this feature put on deactivated accounts. Only
// read now, to unlock those accounts.
const DEACTIVATION_REASON = "prank_reports";

// Stored in users/{uid}.prankWarningMessage as a KEY on the first strike so
// the mobile app can render the notice in the user's language. This is
// account STATE only: flagging a prank sends no push and writes no
// `notifications` document.
const WARNING_KEY = "prank_warning_strike_1";

/**
 * Whether a `users` document currently blocks online reporting.
 *
 * @param {Object} user A raw `users` document.
 * @return {boolean} True when banned, suspended, or locked by the old rule.
 */
function isRestricted(user) {
  const until = user.reportingSuspendedUntil;

  return user.reportingBanned === true ||
    (typeof until === "number" && until > Date.now()) ||
    (user.isDeactivated === true &&
      user.deactivationReason === DEACTIVATION_REASON);
}

/**
 * @param {*} value Any Firestore field value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * Who is calling: a dispatcher or a Super Admin. Anyone else is refused.
 *
 * @param {Firestore} db The Firestore instance.
 * @param {string} uid The caller's UID.
 * @return {Promise<Object>} {actorType, name, department}.
 */
async function resolveCaller(db, uid) {
  const dispatcher = await db.collection("dispatcher").doc(uid).get();

  if (dispatcher.exists) {
    const data = dispatcher.data() || {};
    return {
      actorType: "dispatcher",
      name: clean(data.fullName),
      department: clean(data.department),
      stationId: clean(data.serviceID) || clean(data.assignedAgencyID),
    };
  }

  const admin = await db.collection("superAdmins").doc(uid).get();

  // The primary Super Admin, or a sub-role account that works on reports.
  if (admin.exists && adminHasPrivilege(admin.data(), "all_reports")) {
    return {
      actorType: "superAdmin",
      name: clean(admin.data().fullName),
      department: "",
      stationId: "",
    };
  }

  throw new HttpsError(
      "permission-denied",
      "Only a dispatcher or Super Admin can flag prank reports.",
  );
}

/**
 * Ends a locked citizen's open sessions. The Auth account is NOT disabled:
 * the lock is the Firestore `deactivationReason` (enforced by the rules), so
 * a Super Admin can lift it with a plain client update.
 *
 * @param {string} userId The citizen's UID (the `users` document ID).
 * @param {boolean} locked True after a lock, false after a restore.
 * @return {Promise<boolean>} True when the Auth call succeeded (or no-op).
 */
async function syncSessions(userId, locked) {
  try {
    const auth = getAuth();

    if (locked) {
      await auth.revokeRefreshTokens(userId);
    } else {
      // Repairs accounts that an earlier version of this feature disabled.
      await auth.updateUser(userId, {disabled: false});
    }

    return true;
  } catch (err) {
    if (err.code === "auth/user-not-found") return true;

    logger.error("setReportPrankFlag: Auth sync failed", {
      userId,
      locked,
      err: err.message,
    });

    return false;
  }
}

exports.setReportPrankFlag = onCall(async (request) => {
  // --------------------------------------------------------------------------
  // 1. AUTHENTICATION AND INPUT
  // --------------------------------------------------------------------------
  if (!request.auth) {
    throw new HttpsError(
        "unauthenticated",
        "You must be signed in to flag a report.",
    );
  }

  const reportId = request.data && request.data.reportId;
  const isPrank = request.data && request.data.isPrank;

  if (typeof reportId !== "string" || reportId.trim() === "" ||
      reportId.includes("/")) {
    throw new HttpsError("invalid-argument", "A report ID is required.");
  }

  if (typeof isPrank !== "boolean") {
    throw new HttpsError("invalid-argument", "isPrank must be true or false.");
  }

  const reason = clean(request.data && request.data.reason).slice(0, 500);

  const db = getFirestore();
  const caller = await resolveCaller(db, request.auth.uid);
  const provider = request.auth.token.firebase &&
    request.auth.token.firebase.sign_in_provider;

  const reportRef = db.collection("reports").doc(reportId);

  // --------------------------------------------------------------------------
  // 2. FLAG + COUNT + ENFORCE, ALL IN ONE TRANSACTION
  // --------------------------------------------------------------------------
  // Every transaction for the same reporter reads AND writes users/{uid}, so
  // two dispatchers flagging two reports from one person at the same moment
  // run one after the other instead of both counting "1".
  // All reads come before all writes, as Firestore requires.
  const result = await db.runTransaction(async (tx) => {
    const reportSnap = await tx.get(reportRef);

    if (!reportSnap.exists) {
      throw new HttpsError("not-found", "This report no longer exists.");
    }

    const report = reportSnap.data() || {};

    // A dispatcher may act only when their STATION is the report's primary
    // station or has a response on it (secondary services), the same test as
    // `dispatcherHasResponse` in firestore.rules.
    if (caller.actorType === "dispatcher") {
      let allowed = caller.stationId !== "" &&
        clean(report.serviceID) === caller.stationId;

      if (!allowed && caller.stationId !== "" && caller.department !== "") {
        const respSnap = await tx.get(
            db.collection("responses")
                .doc(`${reportId}_${caller.department}`),
        );

        allowed = respSnap.exists &&
          clean(respSnap.data().serviceID) === caller.stationId;
      }

      if (!allowed) {
        throw new HttpsError(
            "permission-denied",
            "Your station has no response on this report.",
        );
      }
    }

    const userId = clean(report.userID);
    const alreadyInState = (report.isPrank === true) === isPrank;

    let userRef = null;
    let userSnap = null;

    if (userId && !userId.includes("/")) {
      userRef = db.collection("users").doc(userId);
      userSnap = await tx.get(userRef);
    }

    const hasAccount = Boolean(userSnap && userSnap.exists);
    const user = hasAccount ? userSnap.data() || {} : {};

    // ONE counter: users/{uid}.prankStrikes, the same field the mobile app
    // and its trigger use. The new count is worked out exactly the way the
    // trigger does it (current value +1 when flagging, -1 when un-flagging,
    // never below 0), so the dashboard and the phone always agree. Nothing is
    // re-counted from the reports, and no second counter is written.
    const currentStrikes = hasAccount ?
      Math.max(0, Math.trunc(Number(user.prankStrikes) || 0)) : 0;
    const strikeCount = Math.max(0, currentStrikes + (isPrank ? 1 : -1));

    // Every real flag change moves the counter (the mobile trigger does too).
    const touchesUser = hasAccount && !alreadyInState;

    let outcome = hasAccount ? "unflagged" : "none";
    const userUpdate = {};
    const wasRestricted = hasAccount && isRestricted(user);
    let restricted = wasRestricted;
    let banned = hasAccount && user.reportingBanned === true;
    let suspendedUntil = null;
    let legacyUnlocked = false;

    if (touchesUser) {
      const days = strikeCount > 0 && strikeCount < BAN_AT ?
        SUSPENSION_DAYS[strikeCount - 1] : 0;

      banned = strikeCount >= BAN_AT;
      suspendedUntil = days > 0 ? Date.now() + days * DAY_MS : null;
      restricted = banned || suspendedUntil !== null;

      if (!MOBILE_TRIGGER_OWNS_STRIKES) {
        userUpdate.prankStrikes = strikeCount;
        userUpdate.reportingBanned = banned;
        userUpdate.reportingSuspendedUntil = suspendedUntil;
      }

      if (isPrank && strikeCount === 1) {
        userUpdate.prankWarningAt = FieldValue.serverTimestamp();
        userUpdate.prankWarningMessage = WARNING_KEY;
      } else if (strikeCount === 0) {
        // No prank reports left: the warning no longer applies.
        userUpdate.prankWarningAt = FieldValue.delete();
        userUpdate.prankWarningMessage = FieldValue.delete();
      }

      // Unlock an account the old "deactivate at 2 strikes" rule locked.
      if (user.isDeactivated === true &&
          user.deactivationReason === DEACTIVATION_REASON) {
        legacyUnlocked = true;
        userUpdate.isDeactivated = false;
        userUpdate.deactivationReason = FieldValue.delete();
        userUpdate.deactivatedAt = FieldValue.delete();
      }

      if (isPrank) {
        if (banned) outcome = "banned";
        else if (suspendedUntil !== null) outcome = "suspended";
        else outcome = "warned"; // Not reachable while strike 1 suspends.
      } else {
        outcome = wasRestricted && !restricted ? "restored" : "unflagged";
      }
    }

    if (alreadyInState) outcome = "unchanged";

    // ---- writes ----------------------------------------------------------
    if (!alreadyInState) {
      tx.update(reportRef, isPrank ?
        {
          isPrank: true,
          prankFlaggedAt: FieldValue.serverTimestamp(),
          prankFlaggedBy: request.auth.uid,
        } :
        {
          isPrank: false,
          prankFlaggedAt: FieldValue.delete(),
          prankFlaggedBy: FieldValue.delete(),
        });

      // Firestore rejects an update with no fields, and that would cancel the
      // whole flag. From strike 2 on there is nothing for this function to
      // write on the user (the mobile trigger owns the strike fields).
      if (touchesUser && Object.keys(userUpdate).length > 0) {
        tx.update(userRef, userUpdate);
      }

      const audit = (action, category, targetId, targetType, metadata) => {
        const ref = db.collection("audit_logs").doc();

        tx.create(ref, {
          eventId: ref.id,
          action,
          category,
          actorId: request.auth.uid,
          actorType: caller.actorType,
          authType: provider || "unknown",
          source: "server",
          targetId,
          targetType,
          metadata: {actorName: caller.name, ...metadata},
          createdAt: FieldValue.serverTimestamp(),
        });
      };

      audit(
          isPrank ?
            AuditAction.REPORT_PRANK_FLAGGED :
            AuditAction.REPORT_PRANK_UNFLAGGED,
          AuditCategory.REPORT,
          reportId,
          "report",
          {
            referenceNumber: clean(report.referenceNumber),
            incidentType: clean(report.incidentType),
            reporterId: userId,
            strikeCount,
            outcome,
            ...(banned ? {reportingBanned: true} : {}),
            ...(suspendedUntil !== null ? {suspendedUntil} : {}),
            ...(reason ? {reason} : {}),
          },
      );

      if (legacyUnlocked) {
        audit(
            AuditAction.USER_REACTIVATED,
            AuditCategory.USER_MANAGEMENT,
            userId,
            "user",
            {
              reason: DEACTIVATION_REASON,
              strikeCount,
              triggeringReportId: reportId,
            },
        );
      }
    }

    // Only the old lock disabled Auth accounts; repair those.
    const sessionAction = legacyUnlocked ? "restore" : null;

    return {
      userId,
      hasAccount,
      strikeCount,
      outcome,
      restricted,
      banned,
      suspendedUntil,
      sessionAction,
    };
  });

  // --------------------------------------------------------------------------
  // 3. AFTER THE COMMIT: end sessions on a lock, tidy Auth on a restore
  // --------------------------------------------------------------------------
  let authSynced = true;

  if (result.hasAccount && result.sessionAction) {
    authSynced = await syncSessions(
        result.userId,
        result.sessionAction === "lock",
    );
  }

  return {
    reportId,
    isPrank,
    strikeCount: result.strikeCount,
    outcome: result.outcome,
    reportingRestricted: result.restricted,
    reportingBanned: result.banned,
    suspendedUntil: result.suspendedUntil,
    authSynced,
  };
});
