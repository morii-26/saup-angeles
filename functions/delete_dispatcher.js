/**
 * deleteDispatcher: a Super Admin removes a dispatcher account.
 *
 * Why a Cloud Function and not a client-side delete:
 *  - firestore.rules gives clients no delete permission on `dispatcher`.
 *  - Deleting the Firebase Auth login needs the Admin SDK.
 *  - The "an agency keeps at least one dispatcher" rule must be checked and
 *    enforced in the same transaction as the delete, or two Super Admins
 *    deleting the last two dispatchers at the same moment could both pass.
 */

const logger = require("firebase-functions/logger");
const {adminHasPrivilege} = require("./admin_privileges");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const {AuditAction, AuditCategory} = require("./audit");

const MIN_DISPATCHERS_PER_AGENCY = 1;

const LAST_DISPATCHER_MESSAGE =
  "Cannot delete this dispatcher. An agency must have at least one " +
  "active dispatcher.";

/**
 * @param {*} value Any Firestore field value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * Query for everyone who could count as a peer of [target]. Equality filters
 * only, so no composite index is required.
 *
 * Dispatchers created before agencies existed have no agency; they are
 * grouped by department instead (see isSameAgency for the final filter).
 *
 * @param {Firestore} db The Firestore instance.
 * @param {Object} target The dispatcher document being deleted.
 * @return {Query} The peer query.
 */
function peerQuery(db, target) {
  const agencyId = clean(target.assignedAgencyID);
  const dispatchers = db.collection("dispatcher");

  if (agencyId) {
    return dispatchers.where("assignedAgencyID", "==", agencyId);
  }

  return dispatchers.where("department", "==", clean(target.department));
}

/**
 * @param {Object} candidate A dispatcher document's data.
 * @param {string} agencyId The target's agency ("" for a legacy dispatcher).
 * @return {boolean} True when [candidate] is in the same agency.
 */
function isSameAgency(candidate, agencyId) {
  return clean(candidate.assignedAgencyID) === agencyId;
}

exports.deleteDispatcher = onCall(async (request) => {
  // --------------------------------------------------------------------------
  // 1. ONLY A SUPER ADMIN MAY DELETE DISPATCHERS (as in createDispatcher)
  // --------------------------------------------------------------------------
  if (!request.auth) {
    throw new HttpsError(
        "unauthenticated",
        "You must be signed in to delete a dispatcher.",
    );
  }

  const db = getFirestore();

  const adminSnapshot = await db
      .collection("superAdmins")
      .doc(request.auth.uid)
      .get();

  if (
    !adminSnapshot.exists ||
    !adminHasPrivilege(adminSnapshot.data(), "dispatcher_accounts")
  ) {
    throw new HttpsError(
        "permission-denied",
        "You are not allowed to delete dispatchers.",
    );
  }

  const admin = adminSnapshot.data();

  // --------------------------------------------------------------------------
  // 2. VALIDATE INPUT
  // --------------------------------------------------------------------------
  const uid = request.data && request.data.uid;

  if (typeof uid !== "string" || uid.trim() === "" || uid.includes("/")) {
    throw new HttpsError("invalid-argument", "A dispatcher ID is required.");
  }

  const dispatcherRef = db.collection("dispatcher").doc(uid);

  // --------------------------------------------------------------------------
  // 3. CHECK THE AGENCY COUNT AND DELETE IN ONE TRANSACTION
  // --------------------------------------------------------------------------
  // The server SDK locks every document a transaction reads. Two concurrent
  // deletions in the same agency therefore run one after the other: the
  // second one re-reads, sees only one dispatcher left and is refused.
  // All reads come before all writes, as Firestore requires.
  const summary = await db.runTransaction(async (tx) => {
    const targetSnapshot = await tx.get(dispatcherRef);

    if (!targetSnapshot.exists) {
      throw new HttpsError(
          "not-found",
          "This dispatcher no longer exists.",
      );
    }

    const target = targetSnapshot.data() || {};
    const agencyId = clean(target.assignedAgencyID);

    const peersSnapshot = await tx.get(peerQuery(db, target));

    const remaining = peersSnapshot.docs.filter((doc) =>
      doc.id !== uid && isSameAgency(doc.data(), agencyId),
    ).length;

    if (remaining < MIN_DISPATCHERS_PER_AGENCY) {
      throw new HttpsError("failed-precondition", LAST_DISPATCHER_MESSAGE);
    }

    // The dispatcher's profile and their dashboard session marker. The
    // citizen-side marker (sessions/{uid}) goes only when this login was made
    // for the dispatcher alone; a linked account is still a citizen.
    tx.delete(dispatcherRef);
    tx.delete(db.collection("sessions").doc(`${uid}_web`));

    if (target.linkedAccount !== true) {
      tx.delete(db.collection("sessions").doc(uid));
    }

    // The audit entry commits (or fails) together with the deletion.
    const auditRef = db.collection("audit_logs").doc();
    const provider = request.auth.token.firebase &&
      request.auth.token.firebase.sign_in_provider;

    tx.create(auditRef, {
      eventId: auditRef.id,
      action: AuditAction.DISPATCHER_DELETED,
      category: AuditCategory.USER_MANAGEMENT,
      actorId: request.auth.uid,
      actorType: "superAdmin",
      authType: provider || "unknown",
      source: "server",
      targetId: uid,
      targetType: "dispatcher",
      metadata: {
        actorName: clean(admin.fullName),
        employeeId: clean(target.employeeId),
        fullName: clean(target.fullName),
        department: clean(target.department),
        assignedAgencyID: agencyId,
        assignedAgencyName: clean(target.assignedAgencyName),
        remainingInAgency: remaining,
      },
      createdAt: FieldValue.serverTimestamp(),
    });

    return {
      employeeId: clean(target.employeeId),
      remaining,
      linked: target.linkedAccount === true,
    };
  });

  // --------------------------------------------------------------------------
  // 4. CLEAN UP (best effort: the rule is already enforced and committed)
  // --------------------------------------------------------------------------
  let authDeleted = true;

  // A linked account is also the person's citizen login: it stays. Only the
  // dashboard access (the dispatcher profile) is removed.
  if (!summary.linked) {
    try {
      await getAuth().deleteUser(uid);
    } catch (err) {
      if (err.code !== "auth/user-not-found") {
        authDeleted = false;
        logger.error("deleteDispatcher: could not delete Auth user", {
          uid,
          err: err.message,
        });
      }
    }
  }

  try {
    // Removes dispatcher/{uid}/notifications (the document is already gone).
    await db.recursiveDelete(dispatcherRef);
  } catch (err) {
    logger.error("deleteDispatcher: notification cleanup failed", {
      uid,
      err: err.message,
    });
  }

  return {
    deleted: true,
    authDeleted,
    // The login was kept on purpose (it is also a citizen account).
    loginKept: summary.linked,
    employeeId: summary.employeeId,
    remainingInAgency: summary.remaining,
  };
});
