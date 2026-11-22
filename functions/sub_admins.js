"use strict";

/**
 * Super Admin SUB-ROLE accounts: staff who get some of the Super Admin's
 * tabs and actions, chosen privilege by privilege (see admin_privileges.js).
 *
 *   createSubAdmin            makes the account (Auth login + superAdmins doc)
 *   updateSubAdminPrivileges  changes what an account may do
 *   removeSubAdmin            ends the account for good
 *   resendSubAdminCredentials sends the sign-in email again (new password),
 *                             only until the first sign-in
 *
 * Only the PRIMARY Super Admin (`superAdmins/{uid}.role == "superAdmin"`)
 * may call any of them, so a sub-role account can never create or promote
 * another one. Sub-role documents carry `role: "superAdminSub"`: every other
 * function in this project (and the client) tests `role === "superAdmin"`,
 * so a sub-role document grants nothing there. It fails closed.
 *
 * The login is the same kind as the primary Super Admin's: a SADM#### code
 * from the same counter, an Auth address on the superadmin domain, and a
 * temporary password that must be replaced at the first sign-in
 * (`mustChangePassword`). The code, the password and a summary of the
 * privileges are emailed to the person through the same mail pipeline as the
 * other accounts (sendCredentialsEmail in index.js, kind "superAdminSub").
 */

const logger = require("firebase-functions/logger");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const {AuditAction, AuditCategory} = require("./audit");
const {
  SUB_ADMIN_ROLE,
  normalizePrivileges,
  summarizePrivileges,
} = require("./admin_privileges");
const {generateLoginCode, loginEmailFor} = require("./bootstrap");
const {
  checkFullName,
  checkStaffEmail,
  checkMobile,
  checkTemporaryPassword,
} = require("./validation");

const db = getFirestore();

// Least time between two "resend sign-in email" actions for one account.
const RESEND_COOLDOWN_MS = 60 * 1000;

/**
 * The caller's document, or an HttpsError unless they are the PRIMARY Super
 * Admin. Same test as createDispatcher.
 *
 * @param {Object} request The callable request.
 * @param {string} verb What they tried to do, for the error message.
 * @return {Promise<Object>} The caller's superAdmins data.
 */
async function requirePrimary(request, verb) {
  if (!request.auth) {
    throw new HttpsError(
        "unauthenticated",
        `You must be signed in to ${verb}.`,
    );
  }

  const snapshot = await db
      .collection("superAdmins")
      .doc(request.auth.uid)
      .get();

  if (!snapshot.exists || snapshot.data().role !== "superAdmin") {
    throw new HttpsError(
        "permission-denied",
        "Only the primary Super Admin can manage sub-role accounts.",
    );
  }

  return snapshot.data();
}

/**
 * Writes one audit entry. Never throws: the account change has already
 * happened and must not be reported as failed because the log write did.
 *
 * @param {Object} request The callable request (who did it).
 * @param {Object} entry {action, targetId, metadata}.
 * @return {Promise<void>} Resolves when written or logged.
 */
async function audit(request, {action, targetId, metadata}) {
  try {
    const ref = db.collection("audit_logs").doc();
    const provider = request.auth.token.firebase &&
      request.auth.token.firebase.sign_in_provider;

    await ref.create({
      eventId: ref.id,
      action: action,
      category: AuditCategory.USER_MANAGEMENT,
      actorId: request.auth.uid,
      actorType: "superAdmin",
      authType: provider || "unknown",
      source: "server",
      targetId: targetId,
      targetType: "superAdminSub",
      metadata: metadata,
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    logger.error("Sub-admin audit write failed:", {
      action: action,
      message: error && error.message,
    });
  }
}

/**
 * @param {*} value Anything.
 * @return {string} The value as a trimmed string, "" when it is not one.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * The target's document id from a request, or an HttpsError.
 *
 * @param {*} uid The submitted value.
 * @return {string} A usable document id.
 */
function requireUid(uid) {
  if (typeof uid !== "string" || uid.trim() === "" || uid.includes("/")) {
    throw new HttpsError("invalid-argument", "An account ID is required.");
  }

  return uid.trim();
}

/**
 * Builds the sub-role callables.
 *
 * @param {Object} deps
 * @param {Function} deps.sendCredentialsEmail Sends the sign-in email.
 * @param {Function} deps.generateTemporaryPassword Makes a strong password.
 * @param {Array} deps.secrets The SMTP secrets the mail needs.
 * @return {Object} The callables.
 */
function createSubAdminFunctions({
  sendCredentialsEmail,
  generateTemporaryPassword,
  secrets,
}) {
  /**
   * Emails a sub-role account its sign-in details. Never throws: it returns
   * whether the mail was accepted, and logs only codes (never the password).
   *
   * @param {Object} d caller, fullName, email, contactNumber, loginCode,
   *     password, privileges, resent.
   * @return {Promise<boolean>} True when the mail server accepted it.
   */
  async function emailSignInDetails(d) {
    try {
      await sendCredentialsEmail({
        kind: "superAdminSub",
        senderTitle: "Saup Angeles Super Admin",
        fullName: d.fullName,
        email: d.email,
        password: d.password,
        contactNumber: d.contactNumber,
        loginCode: d.loginCode,
        privilegeGroups: summarizePrivileges(d.privileges),
        resent: d.resent === true,
        // Shown as the sender's name, and replies go to them.
        dispatcherName: clean(d.caller.fullName),
        dispatcherEmail: clean(d.caller.email),
      });

      return true;
    } catch (mailError) {
      console.error("Sub-admin sign-in email failed:", {
        code: mailError && mailError.code,
        responseCode: mailError && mailError.responseCode,
        message: mailError && mailError.message,
      });

      return false;
    }
  }

  const createSubAdmin = onCall({secrets}, async (request) => {
    const caller = await requirePrimary(request, "create a sub-role account");
    const data = request.data || {};

    if (
      typeof data.fullName !== "string" ||
      typeof data.email !== "string" ||
      typeof data.contactNumber !== "string" ||
      typeof data.temporaryPassword !== "string"
    ) {
      throw new HttpsError("invalid-argument", "Invalid account information.");
    }

    // Each checker throws an invalid-argument error that is safe to show on
    // the form. They mirror lib/utils/validators.dart.
    const fullName = checkFullName(data.fullName);
    const email = checkStaffEmail(data.email);
    const contactNumber = checkMobile(data.contactNumber);
    const privileges = normalizePrivileges(data.privileges);

    checkTemporaryPassword(data.temporaryPassword);

    let createdUser = null;
    let loginCode;
    let loginEmail;

    try {
      // The contact email is not the Auth address, so "already in use" is
      // checked here. Covers the primary and every sub-role account.
      const duplicate = await db
          .collection("superAdmins")
          .where("email", "==", email)
          .limit(1)
          .get();

      if (!duplicate.empty) {
        throw new HttpsError(
            "already-exists",
            "A Super Admin account with this email already exists.",
        );
      }

      // Same counter and prefix as the primary Super Admin, so the code is
      // unique across both and signs in through the existing SADM path.
      loginCode = await generateLoginCode("SADM", "superAdmins");
      loginEmail = loginEmailFor("superAdmin", loginCode);

      createdUser = await getAuth().createUser({
        email: loginEmail,
        password: data.temporaryPassword,
        displayName: fullName,
      });

      await db.collection("superAdmins").doc(createdUser.uid).set({
        uid: createdUser.uid,
        fullName: fullName,
        // The real address, where the sign-in details are sent.
        email: email,
        contactNumber: contactNumber,
        role: SUB_ADMIN_ROLE,
        privileges: privileges,
        loginCode: loginCode,
        loginEmail: loginEmail,
        // The temporary password must be replaced at the first sign-in.
        mustChangePassword: true,
        createdBy: request.auth.uid,
        createdByName: clean(caller.fullName),
        createdAt: FieldValue.serverTimestamp(),
      });
    } catch (error) {
      // Message only, never anything that could hold the password.
      console.error("createSubAdmin failed:", error && error.message);

      // Do not leave a login without its profile document.
      if (createdUser) {
        try {
          await getAuth().deleteUser(createdUser.uid);
        } catch (cleanupError) {
          console.error("Failed to clean up Auth user:", cleanupError);
        }
      }

      if (error instanceof HttpsError) throw error;

      if (error && error.code === "auth/invalid-password") {
        throw new HttpsError(
            "invalid-argument",
            "The temporary password is not strong enough.",
        );
      }

      throw new HttpsError("internal", "Failed to create the account.");
    }

    // The account exists now. A mail problem must not undo it: the app reports
    // `emailSent: false` and shows the details so the primary Super Admin can
    // hand them over (or press "Resend sign-in email").
    const emailSent = await emailSignInDetails({
      caller: caller,
      fullName: fullName,
      email: email,
      contactNumber: contactNumber,
      loginCode: loginCode,
      password: data.temporaryPassword,
      privileges: privileges,
    });

    await audit(request, {
      action: AuditAction.SUB_ADMIN_CREATED,
      targetId: createdUser.uid,
      metadata: {
        actorName: clean(caller.fullName),
        fullName: fullName,
        loginCode: loginCode,
        privileges: privileges,
        emailSent: emailSent,
      },
    });

    // The password is NOT returned: the primary Super Admin chose it.
    return {
      success: true,
      uid: createdUser.uid,
      loginCode: loginCode,
      loginEmail: loginEmail,
      privileges: privileges,
      emailSent: emailSent,
    };
  });

  const updateSubAdminPrivileges = onCall(async (request) => {
    const caller = await requirePrimary(request, "change privileges");
    const data = request.data || {};
    const uid = requireUid(data.uid);
    const privileges = normalizePrivileges(data.privileges);
    const ref = db.collection("superAdmins").doc(uid);

    // One transaction, so the role check and the write see the same document.
    const summary = await db.runTransaction(async (tx) => {
      const snapshot = await tx.get(ref);

      // Only sub-role accounts can be edited here: never the primary.
      if (!snapshot.exists || snapshot.data().role !== SUB_ADMIN_ROLE) {
        throw new HttpsError(
            "not-found",
            "That sub-role account was not found.",
        );
      }

      const target = snapshot.data();

      tx.update(ref, {
        privileges: privileges,
        privilegesUpdatedAt: FieldValue.serverTimestamp(),
        privilegesUpdatedBy: request.auth.uid,
      });

      return {
        fullName: clean(target.fullName),
        loginCode: clean(target.loginCode),
        previous: Array.isArray(target.privileges) ? target.privileges : [],
      };
    });

    await audit(request, {
      action: AuditAction.SUB_ADMIN_PRIVILEGES_UPDATED,
      targetId: uid,
      metadata: {
        actorName: clean(caller.fullName),
        fullName: summary.fullName,
        loginCode: summary.loginCode,
        privileges: privileges,
        previousPrivileges: summary.previous,
      },
    });

    return {success: true, privileges: privileges};
  });

  const removeSubAdmin = onCall(async (request) => {
    const caller = await requirePrimary(request, "remove a sub-role account");
    const uid = requireUid((request.data || {}).uid);
    const ref = db.collection("superAdmins").doc(uid);

    // Deleting `superAdmins/{uid}` is what ends their access. It is archived
    // first (same collection a replaced primary goes to) so the record of who
    // held it, and what they could do, is kept.
    const summary = await db.runTransaction(async (tx) => {
      const snapshot = await tx.get(ref);

      if (!snapshot.exists || snapshot.data().role !== SUB_ADMIN_ROLE) {
        throw new HttpsError(
            "not-found",
            "That sub-role account was not found.",
        );
      }

      const target = snapshot.data();

      tx.set(db.collection("superAdminHistory").doc(uid), {
        ...target,
        removedAt: FieldValue.serverTimestamp(),
        removedBy: request.auth.uid,
        reason: "sub_admin_removed",
      });
      tx.delete(ref);
      // Signs every open browser of theirs out.
      tx.delete(db.collection("sessions").doc(`${uid}_web`));

      return {
        fullName: clean(target.fullName),
        loginCode: clean(target.loginCode),
        privileges: Array.isArray(target.privileges) ? target.privileges : [],
      };
    });

    // The login was created for this account alone, so it goes too. If that
    // fails, access is already gone with the document: disable it instead.
    let authDeleted = true;

    try {
      await getAuth().revokeRefreshTokens(uid);
      await getAuth().deleteUser(uid);
    } catch (error) {
      authDeleted = false;

      logger.error("Could not delete the sub-role login:", {
        uid: uid,
        code: error && error.code,
      });

      try {
        await getAuth().updateUser(uid, {disabled: true});
      } catch (disableError) {
        logger.error("Could not disable the sub-role login:", {
          uid: uid,
          code: disableError && disableError.code,
        });
      }
    }

    await audit(request, {
      action: AuditAction.SUB_ADMIN_REMOVED,
      targetId: uid,
      metadata: {
        actorName: clean(caller.fullName),
        fullName: summary.fullName,
        loginCode: summary.loginCode,
        privileges: summary.privileges,
        authDeleted: authDeleted,
      },
    });

    return {success: true, authDeleted: authDeleted};
  });

  const resendSubAdminCredentials = onCall({secrets}, async (request) => {
    const caller = await requirePrimary(request, "resend sign-in details");
    const uid = requireUid((request.data || {}).uid);
    const ref = db.collection("superAdmins").doc(uid);
    const snapshot = await ref.get();

    if (!snapshot.exists || snapshot.data().role !== SUB_ADMIN_ROLE) {
      throw new HttpsError(
          "not-found",
          "That sub-role account was not found.",
      );
    }

    const target = snapshot.data();

    // Only while the emailed password is still unused. Once they have chosen
    // their own, a "new first password" would let someone reset a working
    // account's password, which this function must never do.
    if (target.mustChangePassword !== true) {
      throw new HttpsError(
          "failed-precondition",
          "This person has already signed in and chosen their own password.",
      );
    }

    // A short pause between sends keeps this from being used to flood an
    // inbox, and from a double click sending two different passwords.
    const last = Number(target.credentialsResentAtMs) || 0;

    if (Date.now() - last < RESEND_COOLDOWN_MS) {
      throw new HttpsError(
          "resource-exhausted",
          "A sign-in email was just sent. Wait a minute before sending again.",
      );
    }

    // The old password was never stored, so a resend means a NEW one.
    const password = generateTemporaryPassword(16);

    await getAuth().updateUser(uid, {password: password});
    await ref.update({
      credentialsResentAtMs: Date.now(),
      credentialsResentBy: request.auth.uid,
    });

    const privileges = Array.isArray(target.privileges) ?
      target.privileges : [];

    const emailSent = await emailSignInDetails({
      caller: caller,
      fullName: clean(target.fullName),
      email: clean(target.email),
      contactNumber: clean(target.contactNumber),
      loginCode: clean(target.loginCode),
      password: password,
      privileges: privileges,
      resent: true,
    });

    await audit(request, {
      action: AuditAction.SUB_ADMIN_CREDENTIALS_RESENT,
      targetId: uid,
      metadata: {
        actorName: clean(caller.fullName),
        fullName: clean(target.fullName),
        loginCode: clean(target.loginCode),
        emailSent: emailSent,
      },
    });

    // The new password is returned ONLY when it could not be emailed: then
    // nobody else has it, and the primary Super Admin must hand it over.
    return {
      success: true,
      emailSent: emailSent,
      ...(emailSent ? {} : {temporaryPassword: password}),
    };
  });

  return {
    createSubAdmin,
    updateSubAdminPrivileges,
    removeSubAdmin,
    resendSubAdminCredentials,
  };
}

module.exports = {createSubAdminFunctions};
