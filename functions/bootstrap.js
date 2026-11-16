"use strict";

/**
 * First-run setup of the system: registering the FIRST Super Admin.
 *
 * Why callables and not a Firestore query from the page: `superAdmins` can only
 * be read by its owner (firestore.rules), and a signed-out visitor owns
 * nothing, so the sign-in page cannot look at the collection itself. The
 * Admin SDK can, and these two functions reveal only what the page needs:
 *
 *   getBootstrapStatus      {needsSetup, requiresSetupKey}   (no sign-in)
 *   registerFirstSuperAdmin creates the account, once, ever  (no sign-in)
 *
 * registerFirstSuperAdmin works only while `superAdmins` is empty, and is safe
 * against two people registering at the same moment (see the lock below).
 * Only the Super Admin gets the credentials. The backup address is a RECOVERY
 * CONTACT: it cannot sign in, it can only hand the account to a new Super
 * Admin later (see succession.js), which removes the old one's access.
 * Because it is callable by anyone who can reach the site, set
 * BOOTSTRAP_SETUP_KEY (functions/.env) before deploying: the page then also
 * asks for that key, so a stranger who finds the site first cannot claim it.
 */

const crypto = require("crypto");
const logger = require("firebase-functions/logger");
const {defineString} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const {
  LOGIN_DOMAINS,
  checkFullName,
  checkContactEmail,
  checkMobile,
} = require("./validation");

const db = getFirestore();

/**
 * One-time key the first Super Admin must type. Empty = no key is asked for
 * (not recommended). Remove it from functions/.env once setup is done.
 */
const BOOTSTRAP_SETUP_KEY = defineString("BOOTSTRAP_SETUP_KEY", {default: ""});

const LOCK_TTL_MS = 2 * 60 * 1000;

// Setup-key guessing: after MAX_KEY_FAILURES wrong keys the form is closed
// for KEY_LOCKOUT_MS, so the key cannot be brute-forced.
const MAX_KEY_FAILURES = 5;
const KEY_LOCKOUT_MS = 15 * 60 * 1000;

// Longer than the 12 used for dispatchers: this account can do everything.
const SUPER_ADMIN_PASSWORD_LENGTH = 16;
const CODE_DIGITS = 4;
const CODE_MAX = 10 ** CODE_DIGITS - 1;

// nodemailer error codes: the mail server could not be reached or refused us.
const MAIL_ERROR_CODES = [
  "ESOCKET",
  "EAUTH",
  "ECONNECTION",
  "ETIMEDOUT",
  "EENVELOPE",
  "EMESSAGE",
  "EDNS",
];

const ALREADY_SET_UP =
  "This system already has a Super Admin. Please sign in instead.";

/**
 * Next 8-character login code for a role: a 4-letter prefix plus a 4-digit
 * number from a counter that is incremented inside a transaction, so two
 * accounts can never get the same code. Same pattern as responder codes.
 *
 * @param {string} prefix Four capital letters, e.g. "SADM".
 * @param {string} counterName Document in `counters`, e.g. "superAdmins".
 * @return {Promise<string>} e.g. "SADM0001".
 */
async function generateLoginCode(prefix, counterName) {
  const counterRef = db.collection("counters").doc(counterName);
  let nextNumber;

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(counterRef);

    nextNumber = (snapshot.exists ? snapshot.data().lastNumber || 0 : 0) + 1;

    if (nextNumber > CODE_MAX) {
      throw new HttpsError(
          "resource-exhausted",
          "All login codes for this role have been used. " +
          "Contact the system administrator.",
      );
    }

    transaction.set(counterRef, {lastNumber: nextNumber});
  });

  const code = `${prefix}${String(nextNumber).padStart(CODE_DIGITS, "0")}`;

  if (!/^[A-Z]{4}[0-9]{4}$/.test(code)) {
    throw new Error(`Generated an invalid login code: ${code}`);
  }

  return code;
}

/**
 * The Firebase Auth address behind a login code.
 *
 * @param {string} kind "superAdmin", "dispatcher" or "responder".
 * @param {string} code e.g. "SADM0001".
 * @return {string} e.g. "sadm0001@superadmin.saupangeles.app".
 */
function loginEmailFor(kind, code) {
  return `${code.toLowerCase()}@${LOGIN_DOMAINS[kind]}`;
}

/**
 * Hides most of an address so it can be shown back safely: j***@gmail.com.
 *
 * @param {string} email A full address.
 * @return {string} The masked address.
 */
function maskEmail(email) {
  const [local, domain] = email.split("@");

  return `${local[0]}***@${domain}`;
}

/**
 * Constant-time string comparison (hashes first so lengths do not leak).
 *
 * @param {string} a One value.
 * @param {string} b The other.
 * @return {boolean} True when they are equal.
 */
function safeEqual(a, b) {
  const hash = (v) => crypto.createHash("sha256").update(v).digest();

  return crypto.timingSafeEqual(hash(a), hash(b));
}

/**
 * Builds the two callables. The mail and password helpers live in index.js,
 * so they are handed in instead of imported (which would be circular).
 *
 * @param {Object} deps
 * @param {Function} deps.sendCredentialsEmail Sends the onboarding email.
 * @param {Function} deps.generateTemporaryPassword Random password.
 * @param {Array} deps.secrets The SMTP secrets the mail needs.
 * @return {Object} The two callable functions.
 */
function createBootstrapFunctions({
  sendCredentialsEmail,
  generateTemporaryPassword,
  secrets,
}) {
  const getBootstrapStatus = onCall(async () => {
    const admins = await db.collection("superAdmins").limit(1).get();
    const needsSetup = admins.empty;

    return {
      needsSetup: needsSetup,
      requiresSetupKey: needsSetup && BOOTSTRAP_SETUP_KEY.value() !== "",
    };
  });

  const registerFirstSuperAdmin = onCall({secrets}, async (request) => {
    const data = request.data || {};

    // 1. Input, validated like every other account-creation form.
    const fullName = checkFullName(data.fullName);
    const email = checkContactEmail(data.email);
    const contactNumber = checkMobile(data.contactNumber);
    const backupEmail = checkContactEmail(data.backupEmail);

    if (backupEmail === email) {
      throw new HttpsError(
          "invalid-argument",
          "The backup email must be different from your own email, " +
          "otherwise it is not a backup.",
      );
    }

    // 2. The one-time setup key, when one is configured.
    const requiredKey = BOOTSTRAP_SETUP_KEY.value();

    if (requiredKey !== "") {
      const attemptsRef = db.collection("system").doc("bootstrapAttempts");
      const attempts = await attemptsRef.get();
      const state = attempts.exists ? attempts.data() : {};

      if (Date.now() < (state.lockedUntilMs || 0)) {
        throw new HttpsError(
            "resource-exhausted",
            "Too many wrong setup keys. Try again in 15 minutes.",
        );
      }

      const given = typeof data.setupKey === "string" ? data.setupKey : "";

      if (!safeEqual(given.trim(), requiredKey)) {
        const failures = (state.failures || 0) + 1;
        const locked = failures >= MAX_KEY_FAILURES;

        await attemptsRef.set({
          failures: locked ? 0 : failures,
          lockedUntilMs: locked ? Date.now() + KEY_LOCKOUT_MS : 0,
        });

        logger.warn("Wrong Super Admin setup key", {failures: failures});

        throw new HttpsError(
            "permission-denied",
            "The setup key is incorrect.",
        );
      }

      if (attempts.exists) await attemptsRef.delete();
    }

    // 3. Claim the setup. Inside one transaction: no Super Admin exists yet,
    // and nobody else is mid-way through registering. A claim older than
    // LOCK_TTL_MS is a crashed attempt and can be taken over.
    const lockRef = db.collection("system").doc("bootstrap");

    await db.runTransaction(async (transaction) => {
      const lock = await transaction.get(lockRef);
      const admins = await transaction.get(
          db.collection("superAdmins").limit(1),
      );

      if (!admins.empty) {
        throw new HttpsError("failed-precondition", ALREADY_SET_UP);
      }

      const state = lock.exists ? lock.data() : null;

      if (
        state &&
        state.status === "claiming" &&
        Date.now() - (state.claimedAtMs || 0) < LOCK_TTL_MS
      ) {
        throw new HttpsError(
            "aborted",
            "Someone is already setting up the system. Wait a minute and " +
            "reload the page.",
        );
      }

      transaction.set(lockRef, {
        status: "claiming",
        claimedAtMs: Date.now(),
      });
    });

    // 4. Create the account. Anything that fails from here on is undone, so
    // a failed attempt never leaves a half-made Super Admin behind.
    let createdUser = null;
    let adminCreated = false;

    const rollback = async () => {
      try {
        if (createdUser && adminCreated) {
          await db.collection("superAdmins").doc(createdUser.uid).delete();
        }
        if (createdUser) await getAuth().deleteUser(createdUser.uid);
      } catch (cleanupError) {
        logger.error("Super Admin rollback failed:", cleanupError);
      }

      try {
        await lockRef.delete();
      } catch (lockError) {
        logger.error("Could not release the setup lock:", lockError);
      }
    };

    try {
      const loginCode = await generateLoginCode("SADM", "superAdmins");
      const loginEmail = loginEmailFor("superAdmin", loginCode);
      const password = generateTemporaryPassword(SUPER_ADMIN_PASSWORD_LENGTH);

      createdUser = await getAuth().createUser({
        email: loginEmail,
        password: password,
        displayName: fullName,
      });

      await db.collection("superAdmins").doc(createdUser.uid).set({
        uid: createdUser.uid,
        fullName: fullName,
        // The real address (where the credentials were sent), not the login.
        email: email,
        // Recovery contact: cannot sign in, can only transfer the account.
        backupEmail: backupEmail,
        contactNumber: contactNumber,
        role: "superAdmin",
        loginCode: loginCode,
        loginEmail: loginEmail,
        // The emailed password must be replaced at the first sign-in.
        mustChangePassword: true,
        createdBy: "bootstrap",
        createdAt: FieldValue.serverTimestamp(),
      });
      adminCreated = true;

      await lockRef.set({
        status: "done",
        completedAt: FieldValue.serverTimestamp(),
        adminId: createdUser.uid,
      });

      // The code and password exist ONLY in this email: nobody is signed in
      // to be shown them. So a mail failure undoes everything and asks the
      // person to try again, instead of creating an account nobody can use.
      await sendCredentialsEmail({
        kind: "superAdmin",
        fullName: fullName,
        email: email,
        loginCode: loginCode,
        password: password,
        contactNumber: contactNumber,
        backupEmailMasked: maskEmail(backupEmail),
      });

      // The recovery contact is told its role. It gets NO login details.
      await sendCredentialsEmail({
        kind: "superAdminBackup",
        fullName: fullName,
        email: backupEmail,
        ownerEmailMasked: maskEmail(email),
      });

      logger.info("First Super Admin registered", {uid: createdUser.uid});

      return {success: true};
    } catch (error) {
      console.error("registerFirstSuperAdmin failed:", {
        code: error && error.code,
        message: error && error.message,
      });

      await rollback();

      if (error instanceof HttpsError) throw error;

      const mailFailed = error && (
        error.responseCode || MAIL_ERROR_CODES.includes(error.code)
      );

      if (mailFailed) {
        throw new HttpsError(
            "unavailable",
            "The email with your login code could not be sent, so nothing " +
            "was created. Check the mail settings and try again.",
        );
      }

      throw new HttpsError(
          "internal",
          "Setup failed and nothing was created. Please try again.",
      );
    }
  });

  return {getBootstrapStatus, registerFirstSuperAdmin};
}

module.exports = {
  createBootstrapFunctions,
  maskEmail,
  generateLoginCode,
  loginEmailFor,
};
