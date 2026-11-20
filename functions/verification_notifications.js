/**
 * Super Admin verification-queue notifications.
 *
 * Task 1: "notify on arrival". When a citizen account lands in the review
 * queue, a document is written to `admin_notifications` and the Super Admin
 * dashboard (which listens to that collection) shows it straight away.
 *
 * An account lands in the queue when:
 *   - isSetup goes from not-true to true (it finished setting up), or
 *   - verificationStatus goes from rejected back to pending (it resubmitted).
 * In both cases it must end up pending with isSetup true: that is exactly
 * what the dashboard's verification queue shows.
 *
 * Each arrival also stamps `users.verificationSubmittedAt` with the arrival
 * time. That is when the account started waiting, and the scheduled digest
 * (verification_digest.js) and the dashboard's Waiting Time column both count
 * from it. A resubmission restarts the clock.
 *
 * Writes use the Admin SDK and bypass security rules; clients can only READ
 * `admin_notifications` (Super Admins), never write it.
 */

const {onDocumentUpdated} = require("firebase-functions/v2/firestore");
const {Timestamp, getFirestore} = require("firebase-admin/firestore");
const logger = require("firebase-functions/logger");

const {identityOf} = require("./verified_snapshot");
const {
  detectProfileEdit,
  profileEditMessage,
} = require("./profile_edit_logic");

// Firestore triggers must run in the same region as the database
// (asia-southeast1 for this project), like the audit triggers.
const TRIGGER_OPTIONS = {region: "asia-southeast1"};

const NOTIFICATIONS_COLLECTION = "admin_notifications";

// When the account started waiting for review. Written only by this trigger
// (the security rules stop users editing it).
const SUBMITTED_AT_FIELD = "verificationSubmittedAt";

// Values of `alertType`. The Dart AdminNotification model reads the same
// strings (lib/models/admin/admin_notification.dart); keep the two in sync.
const AlertType = Object.freeze({
  NEW_ACCOUNT: "new_account",
  RESUBMISSION: "resubmission",
  STALE_DIGEST: "stale_digest",
  UNVERIFIED_3_DAYS: "unverified_3_days",
  // A set-up citizen edited their profile (see handleProfileEdited).
  PROFILE_EDIT: "profile_edit",
});

/**
 * Lenient read of `users.verificationStatus`, the same rules as the Dart
 * VerificationStatusEnum.parse: "verified" and a legacy `true` mean approved,
 * and anything unknown or missing means pending.
 *
 * @param {*} raw The stored value.
 * @return {string} "approved", "rejected" or "pending".
 */
function normaliseStatus(raw) {
  if (typeof raw === "boolean") return raw ? "approved" : "pending";

  if (typeof raw === "string") {
    switch (raw.trim().toLowerCase()) {
      case "approved":
      case "verified":
        return "approved";
      case "rejected":
        return "rejected";
    }
  }

  return "pending";
}

/**
 * The name the dashboard shows for a citizen: first, middle and last name
 * when present, otherwise the first of fullName, displayName, name or email.
 *
 * @param {Object} data A raw `users` document.
 * @return {string} A readable name, never empty.
 */
function displayName(data) {
  const text = (value) => (typeof value === "string" ? value.trim() : "");

  const composed = [data.firstName, data.middleName, data.lastName]
      .map(text)
      .filter(Boolean)
      .join(" ");

  return (
    composed ||
    text(data.fullName) ||
    text(data.displayName) ||
    text(data.name) ||
    text(data.email) ||
    "A citizen"
  );
}

/**
 * Whether an update puts the account into the review queue, and why.
 *
 * Approving or revoking an account (approved <-> pending) is the reviewer's
 * own action, not an arrival, so it never notifies.
 *
 * @param {Object} before The `users` document before the update.
 * @param {Object} after The `users` document after the update.
 * @return {string|null} An AlertType, or null when nothing arrived.
 */
function classifyArrival(before, after) {
  // Only finished profiles that are waiting for a decision are in the queue.
  if (after.isSetup !== true) return null;
  if (normaliseStatus(after.verificationStatus) !== "pending") return null;

  if (normaliseStatus(before.verificationStatus) === "rejected") {
    return AlertType.RESUBMISSION;
  }

  if (before.isSetup !== true) return AlertType.NEW_ACCOUNT;

  return null;
}

/**
 * The sentence shown on the dashboard banner.
 *
 * @param {string} alertType An AlertType.
 * @param {string} userName The citizen's display name.
 * @return {string} The message.
 */
function messageFor(alertType, userName) {
  return alertType === AlertType.RESUBMISSION ?
    `${userName} resubmitted their documents for verification.` :
    `${userName} finished setting up their account and is waiting ` +
      "for verification.";
}

/**
 * Handles one update of a `users` document: when the update put the account
 * into the review queue, writes an admin notification and starts the
 * account's waiting-time clock.
 *
 * Both steps are idempotent (the document ID is the event ID, and the stamp
 * is the event's own time), so a retried delivery repeats them harmlessly.
 *
 * @param {Object} event The Firestore document-updated event.
 * @return {Promise<void>} Resolves when done (or when nothing arrived).
 */
async function handleUserUpdated(event) {
  if (!event.data) return;

  const before = event.data.before.data() || {};
  const after = event.data.after.data() || {};

  const alertType = classifyArrival(before, after);
  if (!alertType) return;

  const userName = displayName(after);

  // The event's own time (not "now") so a retried delivery of the same event
  // produces the identical document.
  const createdAt = event.time ?
    Timestamp.fromDate(new Date(event.time)) :
    Timestamp.now();

  try {
    // The event ID is the document ID: a retried or duplicate delivery cannot
    // create a second notification.
    await getFirestore()
        .collection(NOTIFICATIONS_COLLECTION)
        .doc(event.id)
        .create({
          eventId: event.id,
          type: "verification",
          alertType: alertType,
          userId: event.params.userId,
          userName: userName,
          message: messageFor(alertType, userName),
          createdAt: createdAt,
        });
  } catch (err) {
    // ALREADY_EXISTS is a retried delivery: carry on to the stamp, which may
    // be the step that failed last time.
    if (err.code !== 6) {
      logger.error("admin notification write failed", {
        eventId: event.id,
        userId: event.params.userId,
        err: err.message,
      });
      throw err;
    }
  }

  try {
    // Updating the document fires this trigger once more, but nothing the
    // classifier looks at changes, so it does not notify again.
    await event.data.after.ref.update({[SUBMITTED_AT_FIELD]: createdAt});
  } catch (err) {
    if (err.code === 5) return; // NOT_FOUND: the account was deleted.

    logger.error("could not stamp the submission time", {
      userId: event.params.userId,
      err: err.message,
    });
    throw err;
  }
}

/**
 * Handles one update of a `users` document: when a citizen who had already
 * finished setting up edits their profile, writes a `profile_edit` admin
 * notification so the Super Admin's bell shows it.
 *
 * Skipped when the update is an arrival in the review queue (a first
 * setup or a resubmission): that already has its own notification.
 *
 * @param {Object} event The Firestore document-updated event.
 * @return {Promise<void>} Resolves when done (or when nothing was edited).
 */
async function handleProfileEdited(event) {
  if (!event.data) return;

  const before = event.data.before.data() || {};
  const after = event.data.after.data() || {};

  if (before.isSetup !== true || after.isSetup !== true) return;
  if (classifyArrival(before, after)) return;

  const edit = detectProfileEdit(before, after, identityOf);
  if (!edit.edited) return;

  const userName = displayName(after);

  const createdAt = event.time ?
    Timestamp.fromDate(new Date(event.time)) :
    Timestamp.now();

  try {
    // The event ID is the document ID: a retried or duplicate delivery
    // cannot create a second notification.
    await getFirestore()
        .collection(NOTIFICATIONS_COLLECTION)
        .doc(event.id)
        .create({
          eventId: event.id,
          type: "profile",
          alertType: AlertType.PROFILE_EDIT,
          userId: event.params.userId,
          userName: userName,
          // Which kinds of details changed, never their values.
          changedFields: edit.changed,
          message: profileEditMessage(userName, edit.changed),
          createdAt: createdAt,
        });
  } catch (err) {
    if (err.code === 6) return; // ALREADY_EXISTS: a retried delivery.

    logger.error("profile edit notification failed", {
      eventId: event.id,
      userId: event.params.userId,
      err: err.message,
    });
    throw err;
  }
}

exports.notifyVerificationArrival = onDocumentUpdated(
    {...TRIGGER_OPTIONS, document: "users/{userId}"},
    handleUserUpdated,
);

exports.notifyProfileEdited = onDocumentUpdated(
    {...TRIGGER_OPTIONS, document: "users/{userId}"},
    handleProfileEdited,
);

// Exported for the unit tests and for the scheduled digest (Task 2).
exports.AlertType = AlertType;
exports.NOTIFICATIONS_COLLECTION = NOTIFICATIONS_COLLECTION;
exports.SUBMITTED_AT_FIELD = SUBMITTED_AT_FIELD;
exports.TRIGGER_OPTIONS = TRIGGER_OPTIONS;
exports.normaliseStatus = normaliseStatus;
exports.displayName = displayName;
exports.classifyArrival = classifyArrival;
exports.messageFor = messageFor;
exports.handleUserUpdated = handleUserUpdated;
exports.handleProfileEdited = handleProfileEdited;
