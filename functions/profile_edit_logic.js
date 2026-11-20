/**
 * Pure rules for "did the reporter edit their profile?".
 *
 * Kept free of firebase imports so it can be unit-tested with `node --test`
 * (see profile_edit_logic.test.js). Used by:
 *   - verified_snapshot.js          to record a new profile snapshot, and
 *   - verification_notifications.js to alert the Super Admin.
 *
 * An edit is detected when, between two versions of a `users` document,
 *   - an identity field changed (name parts, contact number, email, address),
 *     or
 *   - `updatedAt` moved (the reporter app bumps it on every profile save).
 *
 * The Super Admin dashboard and the Cloud Functions never write `updatedAt`
 * or those identity fields while reviewing an account, so approving,
 * rejecting or stamping a waiting-time clock is NOT an edit.
 */

// Identity keys compared, with the label used in the Super Admin message.
const TRACKED_FIELDS = Object.freeze([
  ["fullName", "name"],
  ["contactNumber", "contact number"],
  ["email", "email"],
  ["address", "address"],
]);

const NAME_PARTS = ["firstName", "middleName", "lastName"];

/**
 * Milliseconds since the epoch for any value `updatedAt` has ever held: a
 * Firestore Timestamp, a Date, a number (ms), a numeric string or an
 * ISO-8601 string. Never throws.
 *
 * @param {*} value The stored value.
 * @return {?number} Epoch milliseconds, or null when unreadable.
 */
function millisOf(value) {
  if (value === null || value === undefined) return null;

  if (typeof value.toMillis === "function") {
    const ms = value.toMillis();
    return Number.isFinite(ms) ? ms : null;
  }

  if (value instanceof Date) {
    const ms = value.getTime();
    return Number.isNaN(ms) ? null : ms;
  }

  if (typeof value === "number") return Number.isFinite(value) ? value : null;

  if (typeof value === "string") {
    const text = value.trim();
    if (!text) return null;

    const numeric = Number(text);
    if (Number.isFinite(numeric)) return numeric;

    const parsed = Date.parse(text);
    return Number.isNaN(parsed) ? null : parsed;
  }

  return null;
}

/**
 * Compares two versions of a `users` document.
 *
 * @param {Object} before The document before the update.
 * @param {Object} after The document after the update.
 * @param {function(Object): Object} identityOf Extracts the identity fields
 *     (verified_snapshot.js `identityOf`).
 * @return {{edited: boolean, changed: string[], updatedAtChanged: boolean}}
 *     `changed` holds readable labels such as "name" or "address".
 */
function detectProfileEdit(before, after, identityOf) {
  const was = identityOf(before || {});
  const now = identityOf(after || {});

  const changed = [];

  for (const [key, label] of TRACKED_FIELDS) {
    if ((was[key] || "") !== (now[key] || "")) changed.push(label);
  }

  // A name edit that happens to compose to the same fullName (e.g. moving a
  // word between middle and last name) is still a name edit.
  if (!changed.includes("name") &&
      NAME_PARTS.some((k) => (was[k] || "") !== (now[k] || ""))) {
    changed.push("name");
  }

  const beforeMs = millisOf((before || {}).updatedAt);
  const afterMs = millisOf((after || {}).updatedAt);
  const updatedAtChanged = afterMs !== null && afterMs !== beforeMs;

  return {
    edited: changed.length > 0 || updatedAtChanged,
    changed,
    updatedAtChanged,
  };
}

/**
 * The sentence shown to the Super Admin. Names WHAT changed, never the new
 * values (they are personal data and the reviewer can open the profile).
 *
 * @param {string} userName The citizen's display name.
 * @param {string[]} changed Labels from detectProfileEdit.
 * @return {string} The message.
 */
function profileEditMessage(userName, changed) {
  if (!changed || changed.length === 0) {
    return `${userName} updated their profile.`;
  }

  const list = changed.length === 1 ?
    changed[0] :
    `${changed.slice(0, -1).join(", ")} and ${changed[changed.length - 1]}`;

  return `${userName} updated their profile (${list}).`;
}

exports.TRACKED_FIELDS = TRACKED_FIELDS;
exports.millisOf = millisOf;
exports.detectProfileEdit = detectProfileEdit;
exports.profileEditMessage = profileEditMessage;
