/**
 * Brute-force protection for web sign-in: the pure rules (no Firebase here,
 * so they are easy to test). The callables that use them are in
 * login_guard.js.
 *
 * Failed attempts are counted on three scopes at once. The strictest lock
 * wins:
 *   pair        this identifier from this IP address (stops one person
 *               guessing, and a stranger cannot lock the real owner out from
 *               another network)
 *   identifier  this identifier from anywhere (stops a spread-out attack on
 *               one account, so the limit is higher)
 *   ip          this IP address against any identifier (stops password
 *               spraying, so the limit is higher still)
 *
 * After `free` failures the next try is locked for `baseLockSeconds`, then
 * the lock doubles with every further failure up to `maxLockSeconds`.
 * Counters start over after RESET_AFTER_MS without a failure.
 *
 * Nothing here looks up whether an account exists: any text a person types
 * is counted the same way, so the answer never reveals who has an account.
 */

const crypto = require("crypto");

const SCOPES = Object.freeze(["pair", "identifier", "ip"]);

const POLICY = Object.freeze({
  pair: {free: 5, baseLockSeconds: 30, maxLockSeconds: 15 * 60},
  identifier: {free: 15, baseLockSeconds: 60, maxLockSeconds: 15 * 60},
  ip: {free: 30, baseLockSeconds: 60, maxLockSeconds: 15 * 60},
});

// No failure for this long and the counter starts over.
const RESET_AFTER_MS = 60 * 60 * 1000;

// Counter documents are disposable. Used for the Firestore TTL field.
const DOC_TTL_MS = 24 * 60 * 60 * 1000;

const MAX_IDENTIFIER_LENGTH = 254;

/**
 * @param {number} failures Failures in a row on one scope.
 * @param {{free: number, baseLockSeconds: number, maxLockSeconds: number}} rule
 * @return {number} Seconds the next try must wait (0 = no lock yet).
 */
function lockSeconds(failures, rule) {
  if (failures < rule.free) return 0;

  const doublings = Math.min(failures - rule.free, 20);

  return Math.min(rule.maxLockSeconds, rule.baseLockSeconds * 2 ** doublings);
}

/**
 * @param {Object|null|undefined} state A counter document's data.
 * @param {number} nowMs Now, in epoch milliseconds.
 * @return {number} Whole seconds left on its lock (0 = not locked).
 */
function retryAfterSeconds(state, nowMs) {
  const until = state && state.lockedUntilMs;

  if (typeof until !== "number" || until <= nowMs) return 0;

  return Math.ceil((until - nowMs) / 1000);
}

/**
 * @param {Object<string, Object|null>} states Counter data by scope.
 * @param {number} nowMs Now, in epoch milliseconds.
 * @return {number} The longest wait over all scopes (0 = may try).
 */
function longestWait(states, nowMs) {
  let longest = 0;

  for (const scope of SCOPES) {
    longest = Math.max(longest, retryAfterSeconds(states[scope], nowMs));
  }

  return longest;
}

/**
 * @param {Object|null|undefined} state The scope's current data.
 * @param {string} scope One of SCOPES.
 * @param {number} nowMs Now, in epoch milliseconds.
 * @return {Object} The scope's data after one more failure.
 */
function afterFailure(state, scope, nowMs) {
  const stale = !state ||
    nowMs - (Number(state.lastFailureMs) || 0) > RESET_AFTER_MS;
  const failures = (stale ? 0 : Number(state.failures) || 0) + 1;
  const lock = lockSeconds(failures, POLICY[scope]);

  return {
    scope: scope,
    failures: failures,
    lastFailureMs: nowMs,
    lockedUntilMs: lock > 0 ? nowMs + lock * 1000 : 0,
  };
}

/**
 * @param {*} raw What the client sent as the sign-in identifier.
 * @return {string|null} The identifier cleaned up (trimmed, lower case), or
 *     null when it cannot be one.
 */
function normalizeIdentifier(raw) {
  if (typeof raw !== "string") return null;

  const value = raw.trim().toLowerCase();

  if (value.length < 3 || value.length > MAX_IDENTIFIER_LENGTH) return null;

  return value;
}

/**
 * @param {string} value Text to hash.
 * @return {string} A short, stable, non-readable id for it.
 */
function digest(value) {
  return crypto.createHash("sha256").update(value).digest("hex").slice(0, 32);
}

/**
 * @param {string} identifier A normalized identifier.
 * @param {string|null} ip The caller's IP address, when known.
 * @return {Object<string, string>} Counter document ids by scope. Without an
 *     IP address only the identifier scope exists.
 */
function counterIds(identifier, ip) {
  const ids = {identifier: `identifier_${digest(identifier)}`};

  if (ip) {
    ids.pair = `pair_${digest(`${identifier}|${ip}`)}`;
    ids.ip = `ip_${digest(ip)}`;
  }

  return ids;
}

module.exports = {
  SCOPES,
  POLICY,
  RESET_AFTER_MS,
  DOC_TTL_MS,
  lockSeconds,
  retryAfterSeconds,
  longestWait,
  afterFailure,
  normalizeIdentifier,
  counterIds,
};
