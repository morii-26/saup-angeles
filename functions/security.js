"use strict";

/**
 * Super Admin account security.
 *
 *   notifySuperAdminSignIn       Firestore trigger: every Super Admin sign-in
 *                                is emailed to that Super Admin.
 *   changeSuperAdminPassword     Sets a new password (also ends the forced
 *                                first-sign-in change) and signs every
 *                                device out.
 *   changeSuperAdminRecoveryContact
 *                                Replaces the recovery contact; the old and
 *                                the new contact and the Super Admin are told.
 *
 * Both callables demand a RECENT sign-in (the client re-asks for the current
 * password first), so a session left open on a shared computer cannot be used
 * to change the password or the recovery contact.
 *
 * Limit: the sign-in alert is driven by the audit entry the web app writes at
 * sign-in. A hand-made client that skips that entry would skip the alert
 * too; Firebase's own blocking sign-in function would close that gap but
 * needs the Identity Platform upgrade.
 */

const crypto = require("crypto");
const logger = require("firebase-functions/logger");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const {checkContactEmail} = require("./validation");
const {maskEmail} = require("./bootstrap");
const {AuditAction} = require("./audit");
const {isAnyAdminDoc} = require("./admin_privileges");

const db = getFirestore();

const RECENT_SIGN_IN_MS = 5 * 60 * 1000;
const MIN_PASSWORD_LENGTH = 12;
// Dispatchers keep the 8-character minimum their first password already had.
const MIN_DISPATCHER_PASSWORD_LENGTH = 8;
const MAX_PASSWORD_LENGTH = 128;
const TIME_ZONE = "Asia/Manila";

/**
 * Writes one server-side audit entry (shape in audit.js).
 *
 * @param {Object} entry
 * @param {string} entry.action An AuditAction code.
 * @param {string} entry.actorId Who did it ("system" for the scheduler).
 * @param {string} [entry.actorType] "superAdmin" (default) or "dispatcher".
 * @param {Object} [entry.metadata] Extra details; never a secret.
 * @return {Promise<void>} Resolves when written; never throws.
 */
async function writeSecurityAudit({
  action,
  actorId,
  actorType = "superAdmin",
  metadata = {},
}) {
  const eventId = crypto.randomUUID();
  const system = actorId === "system";

  try {
    await db.collection("audit_logs").doc(eventId).create({
      eventId: eventId,
      action: action,
      category: "auth",
      actorId: actorId,
      actorType: system ? "system" : actorType,
      authType: system ? "unknown" : "password",
      source: "server",
      targetId: null,
      targetType: null,
      metadata: metadata,
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    logger.error("Security audit write failed:", {
      action: action,
      message: error && error.message,
    });
  }
}

/**
 * The signed-in caller's Super Admin document, or an HttpsError.
 *
 * @param {Object} request The callable request.
 * @return {Promise<FirebaseFirestore.DocumentSnapshot>} The document.
 */
async function requireSuperAdmin(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Please sign in first.");
  }

  const snapshot = await db
      .collection("superAdmins")
      .doc(request.auth.uid)
      .get();

  if (!snapshot.exists || snapshot.data().role !== "superAdmin") {
    throw new HttpsError(
        "permission-denied",
        "Only the Super Admin can do this.",
    );
  }

  return snapshot;
}

/**
 * Like requireSuperAdmin, but a sub-role account passes too. Used only for
 * changing one's OWN password, which every account must be able to do (the
 * emailed first password has to be replaced). Everything else in this file
 * stays with the primary Super Admin.
 *
 * @param {Object} request The callable request.
 * @return {Promise<FirebaseFirestore.DocumentSnapshot>} The document.
 */
async function requireAnyAdmin(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Please sign in first.");
  }

  const snapshot = await db
      .collection("superAdmins")
      .doc(request.auth.uid)
      .get();

  if (!snapshot.exists || !isAnyAdminDoc(snapshot.data())) {
    throw new HttpsError(
        "permission-denied",
        "Only a Super Admin account can do this.",
    );
  }

  return snapshot;
}

/**
 * The signed-in caller's dispatcher document (`dispatcher/{uid}`), or an
 * HttpsError.
 *
 * @param {Object} request The callable request.
 * @return {Promise<FirebaseFirestore.DocumentSnapshot>} The document.
 */
async function requireDispatcher(request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Please sign in first.");
  }

  const snapshot = await db
      .collection("dispatcher")
      .doc(request.auth.uid)
      .get();

  if (!snapshot.exists) {
    throw new HttpsError(
        "permission-denied",
        "Only a dispatcher can do this.",
    );
  }

  return snapshot;
}

/**
 * Refuses unless the caller signed in (or re-entered their password) in the
 * last few minutes. `auth_time` is set by Firebase and cannot be forged.
 *
 * @param {Object} request The callable request.
 * @return {void}
 */
function requireRecentSignIn(request) {
  const authTimeMs = Number(request.auth.token.auth_time || 0) * 1000;

  if (Date.now() - authTimeMs > RECENT_SIGN_IN_MS) {
    throw new HttpsError(
        "permission-denied",
        "For your security, enter your current password again and retry.",
    );
  }
}

/**
 * New-password rules: [minLength]-128 characters (12 unless told
 * otherwise), no spaces, upper + lower + digit.
 *
 * @param {*} value The submitted password.
 * @param {number} [minLength] Shortest allowed length.
 * @return {string} The password.
 */
function checkNewPassword(value, minLength = MIN_PASSWORD_LENGTH) {
  const bad = (message) => new HttpsError("invalid-argument", message);

  if (typeof value !== "string" || value.length < minLength) {
    throw bad(`The password needs at least ${minLength} characters.`);
  }

  if (value.length > MAX_PASSWORD_LENGTH) {
    throw bad("The password is too long.");
  }

  if (/\s/.test(value)) throw bad("The password cannot contain spaces.");

  if (!/[A-Z]/.test(value) || !/[a-z]/.test(value) || !/[0-9]/.test(value)) {
    throw bad(
        "The password needs an uppercase letter, a lowercase letter " +
        "and a number.",
    );
  }

  return value;
}

/**
 * Local date and time for emails, in the system's time zone.
 *
 * @param {number} ms Epoch milliseconds.
 * @return {string} e.g. "Nov 8, 2026, 3:42 PM".
 */
function formatWhen(ms) {
  return new Intl.DateTimeFormat("en-PH", {
    dateStyle: "medium",
    timeStyle: "short",
    timeZone: TIME_ZONE,
  }).format(new Date(ms)) + " (Philippine time)";
}

/**
 * Sends a notice and swallows a mail failure: the thing being announced has
 * already happened and must not be undone by a mail hiccup.
 *
 * @param {Function} send sendNoticeEmail.
 * @param {Object} notice {to, subject, lines}.
 * @return {Promise<void>} Resolves always.
 */
async function tryNotify(send, notice) {
  try {
    await send(notice);
  } catch (error) {
    logger.warn("Security notice not sent:", {
      to: maskEmail(notice.to || notice.email || "?@?"),
      code: error && error.code,
    });
  }
}

/**
 * Builds the security functions.
 *
 * @param {Object} deps
 * @param {Function} deps.sendNoticeEmail Plain notice email (index.js).
 * @param {Function} deps.sendCredentialsEmail Onboarding email (index.js).
 * @param {Array} deps.secrets The SMTP secrets the mail needs.
 * @return {Object} The functions to export.
 */
function createSecurityFunctions({
  sendNoticeEmail,
  sendCredentialsEmail,
  secrets,
}) {
  // ── Sign-in alert ─────────────────────────────────────────────────────────
  const notifySuperAdminSignIn = onDocumentCreated(
      {
        region: "asia-southeast1",
        document: "audit_logs/{id}",
        secrets: secrets,
      },
      async (event) => {
        const entry = event.data && event.data.data();

        if (
          !entry ||
          entry.action !== AuditAction.SUPER_ADMIN_LOGIN ||
          entry.source === "server"
        ) {
          return;
        }

        const admin = await db
            .collection("superAdmins")
            .doc(String(entry.actorId))
            .get();

        if (!admin.exists || !admin.data().email) return;

        await tryNotify(sendNoticeEmail, {
          to: admin.data().email,
          subject: "Saup Angeles: new Super Admin sign-in",
          lines: [
            `Hello ${admin.data().fullName},`,
            "Your Super Admin account was signed in on " +
            `${formatWhen(Date.now())}.`,
            "If this was you, nothing more to do. If not, sign in and " +
            "change your password right away, or contact your system " +
            "administrator.",
          ],
        });
      },
  );

  // ── Change password ───────────────────────────────────────────────────────
  const changeSuperAdminPassword = onCall({secrets}, async (request) => {
    const snapshot = await requireAnyAdmin(request);

    requireRecentSignIn(request);

    const newPassword = checkNewPassword((request.data || {}).newPassword);
    const uid = snapshot.id;
    const admin = snapshot.data();

    await getAuth().updateUser(uid, {password: newPassword});

    await snapshot.ref.update({
      mustChangePassword: false,
      passwordChangedAt: FieldValue.serverTimestamp(),
    });

    // Every device, including this one, must sign in again.
    await getAuth().revokeRefreshTokens(uid);

    // The dashboard signs a browser out when the session marker holds a
    // session ID it does not know, so overwriting it kicks every open
    // browser at once instead of waiting for its token to expire.
    await db.collection("sessions").doc(`${uid}_web`).set({
      sessionId: `revoked-${crypto.randomUUID()}`,
      platform: "web",
      updatedAt: FieldValue.serverTimestamp(),
    });

    await writeSecurityAudit({
      action: AuditAction.PASSWORD_CHANGED,
      actorId: uid,
      metadata: {forced: admin.mustChangePassword === true},
    });

    // The owner sees it; so does the recovery contact (no password inside).
    const when = formatWhen(Date.now());

    await tryNotify(sendNoticeEmail, {
      to: admin.email,
      subject: "Saup Angeles: your Super Admin password was changed",
      lines: [
        `Hello ${admin.fullName},`,
        `Your Super Admin password was changed on ${when}. You were signed ` +
        "out everywhere.",
        "If this was not you, contact your system administrator right away.",
      ],
    });

    return {success: true};
  });

  // ── Dispatcher: change own password ───────────────────────────────────────
  // Same safeguards as the Super Admin's: a recent sign-in (the client asks
  // for the current password first), the same strength rules, every device
  // signed out, an audit entry. A dispatcher's login address is a code-based
  // one that cannot receive mail, so a notice goes out only when the
  // document holds a real contact address.
  const changeDispatcherPassword = onCall({secrets}, async (request) => {
    const snapshot = await requireDispatcher(request);

    requireRecentSignIn(request);

    const newPassword = checkNewPassword(
        (request.data || {}).newPassword,
        MIN_DISPATCHER_PASSWORD_LENGTH,
    );
    const uid = snapshot.id;
    const dispatcher = snapshot.data();

    await getAuth().updateUser(uid, {password: newPassword});

    await snapshot.ref.update({
      passwordChangedAt: FieldValue.serverTimestamp(),
    });

    await getAuth().revokeRefreshTokens(uid);

    // Same trick as the Super Admin: a session ID the browser does not know
    // signs every open dashboard out at once.
    await db.collection("sessions").doc(`${uid}_web`).set({
      sessionId: `revoked-${crypto.randomUUID()}`,
      platform: "web",
      updatedAt: FieldValue.serverTimestamp(),
    });

    await writeSecurityAudit({
      action: AuditAction.PASSWORD_CHANGED,
      actorId: uid,
      actorType: "dispatcher",
    });

    const to = String(dispatcher.email || "");

    if (to && !/\.saupangeles\.app$/i.test(to)) {
      await tryNotify(sendNoticeEmail, {
        to: to,
        subject: "Saup Angeles: your dispatcher password was changed",
        lines: [
          `Hello ${dispatcher.fullName || "dispatcher"},`,
          `Your password was changed on ${formatWhen(Date.now())}. You ` +
          "were signed out everywhere.",
          "If this was not you, contact your Super Admin right away.",
        ],
      });
    }

    return {success: true};
  });

  // ── Change the recovery contact ───────────────────────────────────────────
  const changeSuperAdminRecoveryContact = onCall(
      {secrets},
      async (request) => {
        const snapshot = await requireSuperAdmin(request);

        requireRecentSignIn(request);

        const admin = snapshot.data();
        const newBackupEmail = checkContactEmail(
            (request.data || {}).newBackupEmail,
        );

        if (newBackupEmail === String(admin.email).toLowerCase()) {
          throw new HttpsError(
              "invalid-argument",
              "The recovery contact must be someone other than you.",
          );
        }

        if (newBackupEmail === admin.backupEmail) {
          throw new HttpsError(
              "invalid-argument",
              "That is already your recovery contact.",
          );
        }

        if (admin.pendingSuccession) {
          throw new HttpsError(
              "failed-precondition",
              "A handover is scheduled. Cancel it before changing the " +
              "recovery contact.",
          );
        }

        const oldBackupEmail = admin.backupEmail || null;

        await snapshot.ref.update({
          backupEmail: newBackupEmail,
          backupEmailChangedAt: FieldValue.serverTimestamp(),
        });

        // A code already sent to the old contact must stop working.
        await db.collection("system").doc("succession").delete();

        await writeSecurityAudit({
          action: AuditAction.RECOVERY_CONTACT_CHANGED,
          actorId: snapshot.id,
          metadata: {
            from: oldBackupEmail ? maskEmail(oldBackupEmail) : null,
            to: maskEmail(newBackupEmail),
          },
        });

        if (oldBackupEmail) {
          await tryNotify(sendNoticeEmail, {
            to: oldBackupEmail,
            subject: "Saup Angeles: you are no longer the recovery contact",
            lines: [
              `${admin.fullName} replaced the recovery contact of the ` +
              "Super Admin account. You can no longer hand the account " +
              "over.",
            ],
          });
        }

        await tryNotify(sendCredentialsEmail, {
          kind: "superAdminBackup",
          fullName: admin.fullName,
          email: newBackupEmail,
          ownerEmailMasked: maskEmail(admin.email),
        });

        await tryNotify(sendNoticeEmail, {
          to: admin.email,
          subject: "Saup Angeles: recovery contact changed",
          lines: [
            `Hello ${admin.fullName},`,
            `Your recovery contact is now ${maskEmail(newBackupEmail)}.`,
            "If this was not you, change your password and contact your " +
            "system administrator right away.",
          ],
        });

        return {success: true, backupEmail: newBackupEmail};
      },
  );

  return {
    notifySuperAdminSignIn,
    changeSuperAdminPassword,
    changeDispatcherPassword,
    changeSuperAdminRecoveryContact,
  };
}

module.exports = {
  createSecurityFunctions,
  requireSuperAdmin,
  requireDispatcher,
  writeSecurityAudit,
  formatWhen,
  tryNotify,
};
