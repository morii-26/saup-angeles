"use strict";

/**
 * Super Admin succession: how the account passes to a new person when the
 * current Super Admin resigns.
 *
 * The recovery contact (the `backupEmail` saved at registration) can NEVER
 * sign in as the Super Admin. Its only power is this handover, and the
 * handover is slow on purpose:
 *
 *   1. requestSuperAdminSuccession   (no sign-in)
 *        The contact types their address. A 6-digit code is emailed to it
 *        and the current Super Admin is warned. The answer is the same
 *        whether or not the address is registered.
 *   2. completeSuperAdminSuccession  (no sign-in)
 *        The contact types the code and the new Super Admin's details. This
 *        does NOT change anything yet: it SCHEDULES the handover for
 *        SUCCESSION_WAIT_HOURS later (default 24) and emails the current
 *        Super Admin, who can still cancel.
 *   3. cancelSuperAdminSuccession    (current Super Admin, signed in)
 *        Stops a scheduled handover. A recovery contact who is not acting in
 *        good faith therefore cannot take the account while its owner is
 *        around; a Super Admin who really left cannot cancel, so it goes
 *        ahead.
 *   4. runScheduledSuccessions       (every 15 minutes)
 *        Carries out handovers whose time has come: creates the new account
 *        (new login code and password, sent ONLY to the new Super Admin),
 *        then removes the old one for good: the `superAdmins` document is
 *        archived and deleted (that is what the app and firestore.rules
 *        check), the old Auth login is disabled, its tokens are revoked and
 *        its dashboard session is deleted.
 *
 * Set SUCCESSION_WAIT_HOURS=0 in functions/.env to skip the wait (testing).
 *
 * Other rules: the code lasts 10 minutes, works once and allows 5 tries; the
 * old Super Admin's address can never become the new Super Admin or the new
 * recovery contact; only one handover can be scheduled at a time.
 */

const crypto = require("crypto");
const logger = require("firebase-functions/logger");
const {defineString} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const {
  checkEmail,
  checkFullName,
  checkContactEmail,
  checkMobile,
} = require("./validation");

const {generateLoginCode, loginEmailFor, maskEmail} = require("./bootstrap");
const {AuditAction} = require("./audit");
const {
  requireSuperAdmin,
  writeSecurityAudit,
  formatWhen,
  tryNotify,
} = require("./security");

const db = getFirestore();

const SUCCESSION_WAIT_HOURS = defineString("SUCCESSION_WAIT_HOURS", {
  default: "24",
});

const CODE_TTL_MS = 10 * 60 * 1000;
const REQUEST_COOLDOWN_MS = 60 * 1000;
const MAX_CODE_ATTEMPTS = 5;
const MAX_EXECUTION_ATTEMPTS = 3;
const PASSWORD_LENGTH = 16;

// A claim older than this is a crashed run and may be taken over.
const EXECUTION_STALE_MS = 10 * 60 * 1000;

/**
 * @return {number} The wait before a handover, in milliseconds (0 = none).
 */
function waitMs() {
  const hours = Number(SUCCESSION_WAIT_HOURS.value());

  const hourMs = 3600 * 1000;

  return Number.isFinite(hours) && hours >= 0 ? hours * hourMs : 24 * hourMs;
}

/**
 * @param {string} code The 6-digit code.
 * @param {string} uid The Super Admin the code is for.
 * @return {string} A hash to store instead of the code.
 */
function hashCode(code, uid) {
  return crypto.createHash("sha256").update(`${uid}:${code}`).digest("hex");
}

/**
 * Constant-time comparison of two hex hashes.
 *
 * @param {string} a One hash.
 * @param {string} b The other.
 * @return {boolean} True when equal.
 */
function sameHash(a, b) {
  return crypto.timingSafeEqual(Buffer.from(a, "hex"), Buffer.from(b, "hex"));
}

/**
 * The Super Admin whose recovery contact is [backupEmail], or null.
 *
 * @param {string} backupEmail Lower-cased address.
 * @return {Promise<?FirebaseFirestore.QueryDocumentSnapshot>} The document.
 */
async function findAdminByBackup(backupEmail) {
  const found = await db
      .collection("superAdmins")
      .where("backupEmail", "==", backupEmail)
      .limit(1)
      .get();

  return found.empty ? null : found.docs[0];
}

/**
 * Builds the callables and the scheduled runner.
 *
 * @param {Object} deps
 * @param {Function} deps.sendCredentialsEmail Onboarding email (index.js).
 * @param {Function} deps.sendNoticeEmail Plain notice email (index.js).
 * @param {Function} deps.generateTemporaryPassword Random password.
 * @param {Array} deps.secrets The SMTP secrets the mail needs.
 * @return {Object} The functions to export.
 */
function createSuccessionFunctions({
  sendCredentialsEmail,
  sendNoticeEmail,
  generateTemporaryPassword,
  secrets,
}) {
  const stateRef = db.collection("system").doc("succession");

  /**
   * Carries out one scheduled handover. Safe to call twice at once: the
   * first caller marks it `executing`, the second walks away.
   *
   * @param {FirebaseFirestore.DocumentReference} oldRef The old Super Admin.
   * @return {Promise<boolean>} True when the handover was completed.
   */
  async function executeHandover(oldRef) {
    // Claim it.
    const claimed = await db.runTransaction(async (transaction) => {
      const snapshot = await transaction.get(oldRef);
      const pending = snapshot.exists && snapshot.data().pendingSuccession;

      const inProgress = pending && pending.executing === true &&
        Date.now() - (pending.executingSinceMs || 0) < EXECUTION_STALE_MS;

      if (
        !pending ||
        inProgress ||
        (pending.attempts || 0) >= MAX_EXECUTION_ATTEMPTS
      ) {
        return null;
      }

      transaction.update(oldRef, {
        "pendingSuccession.executing": true,
        "pendingSuccession.executingSinceMs": Date.now(),
        "pendingSuccession.attempts": (pending.attempts || 0) + 1,
      });

      return {old: snapshot.data(), pending: pending};
    });

    if (!claimed) return false;

    const oldUid = oldRef.id;
    const {old, pending} = claimed;
    const release = () => oldRef.update({"pendingSuccession.executing": false});

    // The old Super Admin's address must not come back through the new one.
    const oldEmail = String(old.email || "").toLowerCase();

    // Create the new account. Any failure undoes it and leaves the old
    // Super Admin untouched.
    let newUser = null;
    let newDocCreated = false;

    const rollback = async () => {
      try {
        if (newUser && newDocCreated) {
          await db.collection("superAdmins").doc(newUser.uid).delete();
        }
        if (newUser) await getAuth().deleteUser(newUser.uid);
      } catch (cleanupError) {
        logger.error("Succession rollback failed:", cleanupError);
      }
    };

    try {
      if (
        pending.newEmail === oldEmail ||
        pending.newBackupEmail === oldEmail
      ) {
        throw new HttpsError(
            "invalid-argument",
            "The previous Super Admin's email cannot be reused.",
        );
      }

      const loginCode = await generateLoginCode("SADM", "superAdmins");
      const loginEmail = loginEmailFor("superAdmin", loginCode);
      const password = generateTemporaryPassword(PASSWORD_LENGTH);

      newUser = await getAuth().createUser({
        email: loginEmail,
        password: password,
        displayName: pending.newFullName,
      });

      await db.collection("superAdmins").doc(newUser.uid).set({
        uid: newUser.uid,
        fullName: pending.newFullName,
        email: pending.newEmail,
        backupEmail: pending.newBackupEmail,
        contactNumber: pending.newContactNumber,
        role: "superAdmin",
        loginCode: loginCode,
        loginEmail: loginEmail,
        // The emailed password must be replaced at the first sign-in.
        mustChangePassword: true,
        createdBy: "succession",
        predecessorUid: oldUid,
        createdAt: FieldValue.serverTimestamp(),
      });
      newDocCreated = true;

      await sendCredentialsEmail({
        kind: "superAdmin",
        fullName: pending.newFullName,
        email: pending.newEmail,
        loginCode: loginCode,
        password: password,
        contactNumber: pending.newContactNumber,
        backupEmailMasked: maskEmail(pending.newBackupEmail),
      });

      await sendCredentialsEmail({
        kind: "superAdminBackup",
        fullName: pending.newFullName,
        email: pending.newBackupEmail,
        ownerEmailMasked: maskEmail(pending.newEmail),
      });
    } catch (error) {
      console.error("Succession execution failed:", {
        code: error && error.code,
        message: error && error.message,
      });

      await rollback();
      await release();

      return false;
    }

    // Remove the old Super Admin. Deleting `superAdmins/{uid}` is what ends
    // their access; the rest closes every other door.
    const archivedPending = {...pending};

    delete archivedPending.executing;
    delete archivedPending.executingSinceMs;

    const batch = db.batch();

    batch.set(db.collection("superAdminHistory").doc(oldUid), {
      ...old,
      pendingSuccession: archivedPending,
      replacedAt: FieldValue.serverTimestamp(),
      replacedBy: newUser.uid,
      reason: "succession",
    });
    batch.delete(oldRef);
    batch.delete(db.collection("sessions").doc(`${oldUid}_web`));

    await batch.commit();

    try {
      await getAuth().updateUser(oldUid, {disabled: true});
      await getAuth().revokeRefreshTokens(oldUid);
    } catch (authError) {
      // Access is already gone with the document; log so it can be tidied.
      logger.error("Could not disable the old Super Admin login:", {
        uid: oldUid,
        code: authError && authError.code,
      });
    }

    await writeSecurityAudit({
      action: AuditAction.SUCCESSION_COMPLETED,
      actorId: "system",
      metadata: {
        from: oldUid,
        to: newUser.uid,
        requestedBy: maskEmail(pending.requestedBy),
      },
    });

    logger.info("Super Admin succession done", {from: oldUid, to: newUser.uid});

    await tryNotify(sendNoticeEmail, {
      to: old.email,
      subject: "Saup Angeles: your Super Admin access was removed",
      lines: [
        `Hello ${old.fullName},`,
        "The Super Admin account was handed to a new person. Your login " +
        "no longer works.",
        "If you did not expect this, contact your system administrator.",
      ],
    });

    await tryNotify(sendNoticeEmail, {
      to: pending.requestedBy,
      subject: "Saup Angeles: handover complete",
      lines: [
        "The Super Admin account now belongs to " +
        `${pending.newFullName} (${maskEmail(pending.newEmail)}). Their ` +
        "login details were sent to them only.",
      ],
    });

    return true;
  }

  // ── Step 1: email a code to the recovery contact ──────────────────────────
  const requestSuperAdminSuccession = onCall({secrets}, async (request) => {
    const backupEmail = checkEmail((request.data || {}).backupEmail);

    // Same answer for every address, registered or not.
    const reply = {sent: true};

    const admin = await findAdminByBackup(backupEmail);

    if (!admin) return reply;

    const owner = admin.data();

    if (owner.pendingSuccession) return reply;

    const state = (await stateRef.get()).data() || {};

    if (Date.now() - (state.lastRequestMs || 0) < REQUEST_COOLDOWN_MS) {
      return reply;
    }

    const code = String(crypto.randomInt(0, 1000000)).padStart(6, "0");

    await stateRef.set({
      targetUid: admin.id,
      codeHash: hashCode(code, admin.id),
      expiresAtMs: Date.now() + CODE_TTL_MS,
      attempts: 0,
      lastRequestMs: Date.now(),
    });

    await tryNotify(sendNoticeEmail, {
      to: backupEmail,
      subject: "Your Saup Angeles recovery code",
      lines: [
        `Your code is ${code}`,
        "It works once and expires in 10 minutes. Use it to hand the " +
        "Super Admin account to a new person.",
        "If you did not ask for this, ignore this email and do not " +
        "share the code.",
      ],
    });

    // The current Super Admin may still be reachable: warn them.
    await tryNotify(sendNoticeEmail, {
      to: owner.email,
      subject: "Saup Angeles: Super Admin recovery was requested",
      lines: [
        `Hello ${owner.fullName},`,
        "Your recovery contact asked for a code to hand the Super Admin " +
        "account to someone else. Nothing has changed yet.",
        "If you did not expect this, contact your system administrator " +
        "right away.",
      ],
    });

    return reply;
  });

  // ── Step 2: check the code, then SCHEDULE the handover ────────────────────
  const completeSuperAdminSuccession = onCall({secrets}, async (request) => {
    const data = request.data || {};

    const backupEmail = checkEmail(data.backupEmail);
    const code = typeof data.code === "string" ? data.code.trim() : "";
    const newFullName = checkFullName(data.fullName);
    const newEmail = checkContactEmail(data.email);
    const newContactNumber = checkMobile(data.contactNumber);
    const newBackupEmail = checkContactEmail(data.newBackupEmail);

    if (!/^[0-9]{6}$/.test(code)) {
      throw new HttpsError(
          "invalid-argument",
          "Enter the 6-digit code from the email.",
      );
    }

    if (newBackupEmail === newEmail) {
      throw new HttpsError(
          "invalid-argument",
          "The new recovery email must be different from the new Super " +
          "Admin's email.",
      );
    }

    const wrongCode = new HttpsError(
        "permission-denied",
        "That code is wrong or has expired. Request a new one.",
    );

    // 1. The code. Tries are counted BEFORE comparing, so a wrong guess
    // always costs one of the five.
    const oldAdmin = await findAdminByBackup(backupEmail);

    if (!oldAdmin) throw wrongCode;

    const state = (await stateRef.get()).data();

    if (
      !state ||
      state.targetUid !== oldAdmin.id ||
      Date.now() > (state.expiresAtMs || 0)
    ) {
      throw wrongCode;
    }

    if ((state.attempts || 0) >= MAX_CODE_ATTEMPTS) {
      await stateRef.delete();
      throw new HttpsError(
          "resource-exhausted",
          "Too many wrong codes. Request a new one.",
      );
    }

    await stateRef.update({attempts: FieldValue.increment(1)});

    if (!sameHash(hashCode(code, oldAdmin.id), state.codeHash)) throw wrongCode;

    const old = oldAdmin.data();

    // 2. The old Super Admin must not come back through the new account.
    const oldEmail = String(old.email || "").toLowerCase();

    if (newEmail === oldEmail || newBackupEmail === oldEmail) {
      throw new HttpsError(
          "invalid-argument",
          "The previous Super Admin's email cannot be used for the new " +
          "account or its recovery contact.",
      );
    }

    // Single use: gone before anything is scheduled.
    await stateRef.delete();

    // 3. Schedule it. One at a time.
    const delay = waitMs();
    const executeAtMs = Date.now() + delay;

    await db.runTransaction(async (transaction) => {
      const fresh = await transaction.get(oldAdmin.ref);

      if (!fresh.exists || fresh.data().pendingSuccession) {
        throw new HttpsError(
            "failed-precondition",
            "A handover is already scheduled for this account.",
        );
      }

      transaction.update(oldAdmin.ref, {
        pendingSuccession: {
          requestedAtMs: Date.now(),
          executeAtMs: executeAtMs,
          requestedBy: backupEmail,
          newFullName: newFullName,
          newEmail: newEmail,
          newContactNumber: newContactNumber,
          newBackupEmail: newBackupEmail,
          attempts: 0,
        },
      });
    });

    await writeSecurityAudit({
      action: AuditAction.SUCCESSION_SCHEDULED,
      actorId: "system",
      metadata: {
        from: oldAdmin.id,
        requestedBy: maskEmail(backupEmail),
        newSuperAdmin: maskEmail(newEmail),
        executeAtMs: executeAtMs,
      },
    });

    const when = formatWhen(executeAtMs);

    await tryNotify(sendNoticeEmail, {
      to: old.email,
      subject: "Saup Angeles: Super Admin handover scheduled",
      lines: [
        `Hello ${old.fullName},`,
        `Your recovery contact scheduled a handover of the Super Admin ` +
        `account to ${newFullName} (${maskEmail(newEmail)}) for ${when}.`,
        "If you are still the Super Admin, sign in before then and press " +
        "\"Cancel handover\" on your dashboard. If you do nothing, your " +
        "access will be removed at that time.",
      ],
    });

    await tryNotify(sendNoticeEmail, {
      to: backupEmail,
      subject: "Saup Angeles: handover scheduled",
      lines: [
        `The handover to ${newFullName} is scheduled for ${when}. The ` +
        "current Super Admin was told and can cancel it until then.",
      ],
    });

    // No wait configured: do it now.
    if (delay === 0) {
      await executeHandover(oldAdmin.ref);

      return {success: true, scheduled: false};
    }

    return {success: true, scheduled: true, executeAtMs: executeAtMs};
  });

  // ── The current Super Admin stops it ──────────────────────────────────────
  const cancelSuperAdminSuccession = onCall({secrets}, async (request) => {
    const snapshot = await requireSuperAdmin(request);

    const pending = await db.runTransaction(async (transaction) => {
      const fresh = await transaction.get(snapshot.ref);
      const current = fresh.data().pendingSuccession;

      if (!current) {
        throw new HttpsError(
            "failed-precondition",
            "No handover is scheduled.",
        );
      }

      if (current.executing === true) {
        throw new HttpsError(
            "failed-precondition",
            "The handover is already in progress and cannot be cancelled.",
        );
      }

      transaction.update(snapshot.ref, {
        pendingSuccession: FieldValue.delete(),
      });

      return current;
    });

    const admin = snapshot.data();

    await writeSecurityAudit({
      action: AuditAction.SUCCESSION_CANCELLED,
      actorId: snapshot.id,
      metadata: {requestedBy: maskEmail(pending.requestedBy)},
    });

    await tryNotify(sendNoticeEmail, {
      to: pending.requestedBy,
      subject: "Saup Angeles: handover cancelled",
      lines: [
        `${admin.fullName} is still the Super Admin and cancelled the ` +
        "scheduled handover. Nothing changed.",
      ],
    });

    await tryNotify(sendNoticeEmail, {
      to: admin.email,
      subject: "Saup Angeles: handover cancelled",
      lines: [
        `Hello ${admin.fullName},`,
        "You cancelled the scheduled handover. You remain the Super Admin.",
        "If you do not trust your recovery contact, change it from your " +
        "profile page.",
      ],
    });

    return {success: true};
  });

  // ── The clock ─────────────────────────────────────────────────────────────
  const runScheduledSuccessions = onSchedule(
      {
        region: "asia-southeast1",
        schedule: "every 15 minutes",
        timeZone: "Asia/Manila",
        timeoutSeconds: 300,
        secrets: secrets,
      },
      async () => {
        const due = await db
            .collection("superAdmins")
            .where("pendingSuccession.executeAtMs", "<=", Date.now())
            .get();

        for (const doc of due.docs) {
          try {
            await executeHandover(doc.ref);
          } catch (error) {
            logger.error("Scheduled succession failed:", {
              uid: doc.id,
              message: error && error.message,
            });
          }
        }
      },
  );

  return {
    requestSuperAdminSuccession,
    completeSuperAdminSuccession,
    cancelSuperAdminSuccession,
    runScheduledSuccessions,
  };
}

module.exports = {createSuccessionFunctions};
