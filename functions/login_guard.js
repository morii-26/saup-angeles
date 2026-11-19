/**
 * Brute-force protection for web sign-in (rules in login_guard_logic.js).
 *
 * The browser asks BEFORE it sends a password to Firebase Auth, and reports
 * a wrong password AFTER Firebase Auth refuses it:
 *
 *   checkLoginAllowed  {identifier}  -> {allowed, retryAfterSeconds}
 *   reportFailedLogin  {identifier}  -> {allowed, retryAfterSeconds}
 *   clearLoginAttempts {}            -> {ok: true}   (signed in only)
 *
 * Attempt counters live in `loginAttempts` (server only, see
 * firestore.rules). Only a hash of the identifier and the IP address is
 * stored. These callables never check whether an account exists, so their
 * answers cannot be used to find out who has one.
 *
 * Limits worth knowing about:
 *  - A failure is reported by the browser, so someone who talks to Firebase
 *    Auth directly (skipping this app) is not counted here. Firebase Auth's
 *    own throttling is the backstop for that.
 *  - While a scope is locked, further reports do not extend the lock, so
 *    forged reports cannot keep an account locked for ever.
 *  - Clearing needs a real sign-in: the identifier is read from the signed-in
 *    user's token, so nobody can reset their own counter by just asking.
 *
 * Turn on a Firestore TTL policy for `loginAttempts` on the `expireAt` field
 * so old counters delete themselves.
 */

const logger = require("firebase-functions/logger");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {
  getFirestore,
  FieldValue,
  Timestamp,
} = require("firebase-admin/firestore");

const {
  SCOPES,
  DOC_TTL_MS,
  longestWait,
  afterFailure,
  normalizeIdentifier,
  counterIds,
} = require("./login_guard_logic");

const COLLECTION = "loginAttempts";

/**
 * @param {Object} request The callable request.
 * @return {string|null} The caller's IP address, when known.
 */
function callerIp(request) {
  const raw = request.rawRequest;
  const ip = raw && typeof raw.ip === "string" ? raw.ip.trim() : "";

  return ip || null;
}

/**
 * @param {*} data The callable's data.
 * @return {string} The cleaned-up identifier.
 */
function requireIdentifier(data) {
  const identifier = normalizeIdentifier((data || {}).identifier);

  if (!identifier) {
    throw new HttpsError("invalid-argument", "Enter your email or login code.");
  }

  return identifier;
}

/**
 * @param {number} wait Seconds to wait (0 = may try).
 * @return {{allowed: boolean, retryAfterSeconds: number}} The answer.
 */
function answer(wait) {
  return {allowed: wait === 0, retryAfterSeconds: wait};
}

/**
 * Reads the counters for one identifier and IP address.
 *
 * @param {FirebaseFirestore.Firestore} db The database.
 * @param {Object<string, string>} ids Counter ids by scope.
 * @param {FirebaseFirestore.Transaction} [transaction] Read inside this one.
 * @return {Promise<Object<string, Object|null>>} Counter data by scope.
 */
async function readStates(db, ids, transaction) {
  const states = {};

  await Promise.all(Object.entries(ids).map(async ([scope, id]) => {
    const ref = db.collection(COLLECTION).doc(id);
    const snap = transaction ? await transaction.get(ref) : await ref.get();

    states[scope] = snap.exists ? snap.data() : null;
  }));

  return states;
}

const checkLoginAllowed = onCall(async (request) => {
  const identifier = requireIdentifier(request.data);
  const db = getFirestore();
  const ids = counterIds(identifier, callerIp(request));
  const states = await readStates(db, ids);

  return answer(longestWait(states, Date.now()));
});

const reportFailedLogin = onCall(async (request) => {
  const identifier = requireIdentifier(request.data);
  const db = getFirestore();
  const ids = counterIds(identifier, callerIp(request));

  const result = await db.runTransaction(async (transaction) => {
    const now = Date.now();
    const states = await readStates(db, ids, transaction);

    // Already locked: the browser should not have tried. Count nothing, so
    // repeated reports cannot stretch the lock.
    const current = longestWait(states, now);

    if (current > 0) return {wait: current, counted: false};

    const next = {};

    for (const scope of SCOPES) {
      if (!ids[scope]) continue;

      next[scope] = afterFailure(states[scope], scope, now);

      transaction.set(db.collection(COLLECTION).doc(ids[scope]), {
        ...next[scope],
        expireAt: Timestamp.fromMillis(now + DOC_TTL_MS),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }

    return {wait: longestWait(next, now), counted: true};
  });

  if (result.counted && result.wait > 0) {
    logger.warn("Sign-in temporarily locked after repeated failures.", {
      retryAfterSeconds: result.wait,
    });
  }

  return answer(result.wait);
});

const clearLoginAttempts = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in first.");
  }

  const identifier = normalizeIdentifier(request.auth.token.email);

  // Accounts without an email have no counters to clear.
  if (!identifier) return {ok: true};

  const db = getFirestore();
  const ids = counterIds(identifier, callerIp(request));

  // Not the ip scope: it counts other people's guesses from this address too.
  const refs = [ids.identifier, ids.pair]
      .filter(Boolean)
      .map((id) => db.collection(COLLECTION).doc(id));

  await Promise.all(refs.map((ref) => ref.delete()));

  return {ok: true};
});

module.exports = {checkLoginAllowed, reportFailedLogin, clearLoginAttempts};
