/**
 * Shared audit-log helpers. Server-side writes to `audit_logs`.
 *
 * Document shape (identical to the client AuditLoggerService and the mobile
 * app):
 *   eventId, action, category, actorId, actorType, authType, source,
 *   targetId, targetType, metadata, createdAt
 */

const logger = require("firebase-functions/logger");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

// Mirror of the Dart AuditAction enum (lib/models/audit/audit_action.dart).
// Keep the two in sync: the `code` strings are the contract.
const AuditAction = Object.freeze({
  // Existing mobile actions
  LOGIN: "auth.login",
  LOGOUT: "auth.logout",
  PASSWORD_CHANGED: "auth.password_changed",
  PASSWORD_CHANGE_FAILED: "auth.password_change_failed",
  PHONE_LINKED: "auth.phone_linked",
  REACTIVATION_OTP_VERIFIED: "auth.reactivation_otp_verified",
  REACTIVATION_OTP_FAILED: "auth.reactivation_otp_failed",
  EMERGENCY_CALL_INITIATED: "emergency.call_initiated",
  SMS_FALLBACK_LAUNCHED: "emergency.sms_fallback_launched",
  REPORT_SUBMIT_FAILED: "report.submit_failed",

  // Dispatcher and web auth
  DISPATCHER_LOGIN: "auth.dispatcher_login",
  DISPATCHER_LOGOUT: "auth.dispatcher_logout",
  SUPER_ADMIN_LOGIN: "auth.super_admin_login",
  SUPER_ADMIN_LOGOUT: "auth.super_admin_logout",
  SESSION_REVOKED: "auth.session_revoked",

  // Super Admin account security (security.js, succession.js)
  RECOVERY_CONTACT_CHANGED: "auth.recovery_contact_changed",
  SUCCESSION_SCHEDULED: "auth.succession_scheduled",
  SUCCESSION_CANCELLED: "auth.succession_cancelled",
  SUCCESSION_COMPLETED: "auth.succession_completed",

  // Dispatcher report management
  REPORT_CREATE_SMS: "report.create_sms",
  REPORT_CREATE_WALK_IN: "report.create_walk_in",
  REPORT_FORWARDED: "report.forwarded",
  REPORT_DISPATCH: "report.dispatch",
  REPORT_PRIORITY_UPDATED: "report.priority_updated",
  REPORT_FIRE_TYPE_UPDATED: "report.fire_type_updated",
  REPORT_EXPORT_PDF: "report.export_pdf",
  REPORT_PRANK_FLAGGED: "report.prank_flagged",
  REPORT_PRANK_UNFLAGGED: "report.prank_unflagged",

  // Responder management
  RESPONDER_CREATED: "responder.created",

  // Super Admin
  USER_VERIFIED: "user.verified",
  EMERGENCY_SERVICE_CREATED: "emergency_service.created",
  // A Discover-added station got a new Station ID (places_discovery.js).
  // category: emergency_service. targetId: the NEW ID. metadata: actorName,
  // oldId, newId, name, serviceType.
  EMERGENCY_SERVICE_ID_CHANGED: "emergency_service.id_changed",
  DISPATCHER_DELETED: "dispatcher.deleted",
  USER_DEACTIVATED: "user.deactivated",
  USER_REACTIVATED: "user.reactivated",

  // Super Admin sub-role accounts (sub_admins.js). category: user_management.
  // metadata: actorName, fullName, loginCode, privileges (and, for an update,
  // previousPrivileges).
  SUB_ADMIN_CREATED: "admin.sub_role_created",
  SUB_ADMIN_PRIVILEGES_UPDATED: "admin.sub_role_privileges_updated",
  SUB_ADMIN_REMOVED: "admin.sub_role_removed",
  // metadata: actorName, fullName, loginCode, emailSent.
  SUB_ADMIN_CREDENTIALS_RESENT: "admin.sub_role_credentials_resent",

  // Backup and restore (backup.js)
  BACKUP_CREATED: "backup.created",
  BACKUP_RESTORED: "backup.restored",
  BACKUP_DOWNLOADED: "backup.downloaded",
  BACKUP_DELETED: "backup.deleted",
  // Automatic daily backup turned on / off or moved to another time.
  // metadata: enabled, hour, minute, previousEnabled, previousHour,
  // previousMinute, scope, serviceID.
  BACKUP_SCHEDULE_CHANGED: "backup.schedule_changed",

  // Shared app clock (written by the web app)
  SYSTEM_CLOCK_CHANGED: "system.clock_changed",
});

const AuditCategory = Object.freeze({
  AUTH: "auth",
  EMERGENCY: "emergency",
  REPORT: "report",
  RESPONDER: "responder",
  EMERGENCY_SERVICE: "emergency_service",
  USER_MANAGEMENT: "user_management",
  BACKUP: "backup",
  SYSTEM: "system",
});

const USER_LIKE = "api_key"; // Firestore auth-context: a signed-in app user.
const NON_USER_AUTH_TYPES = [
  "service_account",
  "system",
  "unauthenticated",
  "unknown",
];

// Small per-instance cache so a burst of events doesn't re-read the same
// actor documents. Entries expire so renamed accounts are picked up.
const ACTOR_CACHE_MS = 5 * 60 * 1000;
const actorCache = new Map();

/**
 * Whether a Firestore auth-context event came from a signed-in app user.
 *
 * @param {Object} event The Firestore event with auth context.
 * @return {boolean} True when event.authId is a real end-user UID.
 */
function isEndUserEvent(event) {
  return Boolean(
      event.authId &&
      (event.authType === USER_LIKE ||
        !NON_USER_AUTH_TYPES.includes(event.authType)),
  );
}

/**
 * Works out who an actor is from their UID.
 * Checks superAdmins, dispatcher, responders, then users.
 *
 * @param {string} uid The actor's Firebase Auth UID.
 * @param {Object} db Firestore instance.
 * @return {Promise<{actorType: string, name: string}>} The actor details.
 */
async function resolveActor(uid, db = getFirestore()) {
  const cached = actorCache.get(uid);
  if (cached && cached.expires > Date.now()) return cached.value;

  const sources = [
    ["superAdmins", "superAdmin"],
    ["dispatcher", "dispatcher"],
    ["responders", "responder"],
    ["users", "user"],
  ];

  let value = {actorType: "user", name: ""};

  for (const [collection, actorType] of sources) {
    const snapshot = await db.collection(collection).doc(uid).get();

    if (snapshot.exists) {
      const data = snapshot.data() || {};

      // A superAdmins document only counts with role "superAdmin" or
      // "superAdminSub" (a sub-role account, logged as a Super Admin actor).
      if (
        collection === "superAdmins" &&
        data.role !== "superAdmin" &&
        data.role !== "superAdminSub"
      ) {
        continue;
      }

      const name =
        data.fullName ||
        [data.firstName, data.lastName].filter(Boolean).join(" ") ||
        "";
      value = {actorType, name};
      break;
    }
  }

  actorCache.set(uid, {value, expires: Date.now() + ACTOR_CACHE_MS});

  return value;
}

/**
 * Sign-in method of an Auth account: password, phone, custom, or the raw
 * provider ID. "unknown" if it cannot be read.
 *
 * @param {string} uid The user's UID.
 * @return {Promise<string>} The auth type.
 */
async function resolveAuthType(uid) {
  try {
    const user = await getAuth().getUser(uid);
    const ids = user.providerData.map((p) => p.providerId);

    if (ids.includes("password")) return "password";
    if (ids.includes("phone")) return "phone";
    if (ids.length === 0) return "custom";

    return ids[0];
  } catch (err) {
    return "unknown";
  }
}

/**
 * Who performed a write seen by a Firestore trigger.
 *
 * The auth context is authoritative for writes from the web/mobile apps: it
 * is set by Firebase, so a client cannot forge it. For writes made with the
 * Admin SDK (callable functions) there is no end user, so we fall back to a
 * field the function itself wrote (createdBy), and failing that "system".
 *
 * @param {Object} event The Firestore event with auth context.
 * @param {string|undefined} fallbackUid UID from a server-written field.
 * @param {Object} db Firestore instance.
 * @return {Promise<Object>} {actorId, actorType, authType, actorName}.
 */
async function resolveEventActor(event, fallbackUid, db = getFirestore()) {
  const uid = isEndUserEvent(event) ? event.authId : fallbackUid;

  if (!uid) {
    return {
      actorId: "system",
      actorType: "system",
      authType: "unknown",
      actorName: "",
    };
  }

  const [actor, authType] = await Promise.all([
    resolveActor(uid, db),
    resolveAuthType(uid),
  ]);

  return {
    actorId: uid,
    actorType: actor.actorType,
    authType: authType,
    actorName: actor.name,
  };
}

/**
 * Writes one audit entry. Idempotent: the document ID is derived from the
 * event ID, so a retried or duplicate delivery cannot log twice.
 *
 * @param {Object} event The triggering event (needs `id`).
 * @param {Object} entry Audit fields (action, category, actorId, ...).
 * @param {Object} options {suffix, db}. Use `suffix` when one event yields
 *     several audit entries, so each gets its own stable document ID.
 * @return {Promise<void>} Resolves when written (or already present).
 */
async function writeAudit(event, entry, options = {}) {
  const db = options.db || getFirestore();
  const docId = options.suffix ? `${event.id}_${options.suffix}` : event.id;

  try {
    await db.collection("audit_logs").doc(docId).create({
      targetId: null,
      targetType: null,
      metadata: {},
      ...entry,
      source: "server",
      eventId: docId,
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (err) {
    if (err.code === 6) return; // ALREADY_EXISTS: a retried delivery.
    logger.error("audit write failed", {eventId: docId, err: err.message});
    throw err;
  }
}

/**
 * ISO-8601 UTC string for a Firestore Timestamp (or Date), or null.
 *
 * @param {*} value A Timestamp, Date or anything else.
 * @return {string|null} The ISO string.
 */
function toIso(value) {
  if (!value) return null;
  if (typeof value.toDate === "function") return value.toDate().toISOString();
  if (value instanceof Date) return value.toISOString();

  return null;
}

/**
 * Report audit metadata, in the agreed shape. clientCreatedAt is the
 * report's own creation time (from the mobile/web client that filed it).
 *
 * @param {Object} data A raw `reports` document.
 * @param {Object} extra Extra fields merged in (responder info, ...).
 * @return {Object} The metadata map.
 */
function reportMetadata(data, extra = {}) {
  let reportType = data.reportType || "standard";

  if (data.source === "sms" ||
      String(data.reportType).toLowerCase() === "sms") {
    reportType = "sms";
  } else if (reportType === "normal") {
    reportType = "standard";
  }

  const count = (value) => (Array.isArray(value) ? value.length : 0);

  return {
    referenceNumber: data.referenceNumber || "",
    incidentType: data.incidentType || "",
    policeConcernType: data.policeConcernType || null,
    fireType: data.fireType || null,
    priority: data.priority || "",
    reportType: reportType,
    guidanceAnswerCount: count(data.guidanceAnswers),
    attachmentCount: count(data.attachments),
    victimCount: count(data.victims),
    clientCreatedAt: toIso(data.createdAt),
    ...extra,
  };
}

module.exports = {
  AuditAction,
  AuditCategory,
  isEndUserEvent,
  resolveActor,
  resolveAuthType,
  resolveEventActor,
  writeAudit,
  toIso,
  reportMetadata,
};
