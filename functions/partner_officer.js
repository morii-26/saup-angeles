/**
 * Buddy system (police): partner officers are NON-LOGIN profiles that a police
 * dispatcher can pair with a primary responder when dispatching.
 *
 * A partner lives in `responders/{autoId}` next to the real responder
 * accounts, flagged `accountType: "partner"` + `isDummy: true`. There is no
 * Firebase Auth user behind it (the document id is NOT an auth uid), so it can
 * never sign in, never appears in session management, and never satisfies the
 * `isResponder()` rule in firestore.rules.
 *
 *  - createPartnerOfficer         (callable)  creates a partner profile.
 *  - releasePartnerOnResponseEnd  (trigger)   frees a partner when the incident
 *    they were paired on is resolved or they are removed from it. The
 *    responder mobile app only knows about the primary responder, so without
 *    this the partner would stay locked (isAvailable: false) forever.
 */

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {onDocumentUpdated} = require("firebase-functions/v2/firestore");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");
const {checkFullName, checkMobile} = require("./validation");

const PARTNER_ACCOUNT_TYPE = "partner";

// Firestore triggers must run in the database's region (see audit_triggers.js).
const TRIGGER_OPTIONS = {region: "asia-southeast1"};

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

exports.createPartnerOfficer = onCall(async (request) => {
  const db = getFirestore();

  if (!request.auth) {
    throw new HttpsError(
        "unauthenticated",
        "You must be signed in to add a partner officer.",
    );
  }

  const dispatcherSnap = await db
      .collection("dispatcher")
      .doc(request.auth.uid)
      .get();

  if (!dispatcherSnap.exists) {
    throw new HttpsError(
        "permission-denied",
        "You are not authorized to add partner officers.",
    );
  }

  const dispatcher = dispatcherSnap.data();

  // The buddy system is a police workflow.
  if (dispatcher.department !== "police") {
    throw new HttpsError(
        "permission-denied",
        "Only police dispatchers can add partner officers.",
    );
  }

  // Inherited from the dispatcher, never taken from the request, so a client
  // cannot put a partner in someone else's station.
  const agencyId = clean(dispatcher.assignedAgencyID);
  const agencyName = clean(dispatcher.assignedAgencyName);

  if (agencyId === "") {
    throw new HttpsError(
        "failed-precondition",
        "No agency is assigned to your account yet. " +
        "Ask a Super Admin to assign one.",
    );
  }

  const data = request.data || {};
  const fullName = clean(data.fullName);
  const badgeNumber = clean(data.badgeNumber);
  const contactNumber = clean(data.contactNumber);
  const rank = clean(data.rank);
  const unit = clean(data.unit);

  if (fullName === "" || badgeNumber === "" || contactNumber === "") {
    throw new HttpsError(
        "invalid-argument",
        "Full name, badge number and contact number are required.",
    );
  }

  // Same rule as the form: an 11-digit mobile number starting 09 (a +63
  // number is converted). Throws an invalid-argument error otherwise.
  const canonicalContact = checkMobile(contactNumber);
  checkFullName(fullName);

  if (
    fullName.length > 100 || badgeNumber.length > 30 ||
    rank.length > 20 || unit.length > 60
  ) {
    throw new HttpsError("invalid-argument", "A field is too long.");
  }

  // One badge number per station. Equality filters only: no composite index.
  const duplicate = await db
      .collection("responders")
      .where("accountType", "==", PARTNER_ACCOUNT_TYPE)
      .where("assignedAgencyID", "==", agencyId)
      .where("badgeNumber", "==", badgeNumber)
      .limit(1)
      .get();

  if (!duplicate.empty) {
    throw new HttpsError(
        "already-exists",
        "A partner officer with this badge number already exists " +
        "in your station.",
    );
  }

  const ref = db.collection("responders").doc();

  try {
    await ref.set({
      id: ref.id,
      // The discriminator. Both are written so either can be queried.
      accountType: PARTNER_ACCOUNT_TYPE,
      isDummy: true,
      fullName: fullName,
      badgeNumber: badgeNumber,
      rank: rank,
      unit: unit,
      contactNumber: canonicalContact,
      // Same role/department as a real police responder, so every existing
      // department/role filter keeps working. No email: there is no login.
      email: "",
      responderCode: "",
      role: "policeOfficer",
      department: "police",
      serviceID: agencyId,
      assignedAgencyID: agencyId,
      assignedAgencyName: agencyName,
      isActive: true,
      // Free to be paired. The dispatch transaction locks it while it is on
      // an incident; releasePartnerOnResponseEnd frees it.
      isAvailable: true,
      isOnDuty: true,
      createdBy: request.auth.uid,
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    console.error("createPartnerOfficer failed:", error && error.message);
    throw new HttpsError("internal", "Failed to add partner officer.");
  }

  return {partnerId: ref.id};
});

exports.releasePartnerOnResponseEnd = onDocumentUpdated(
    {...TRIGGER_OPTIONS, document: "responses/{responseId}"},
    async (event) => {
      if (!event.data) return;

      const before = event.data.before.data() || {};
      const after = event.data.after.data() || {};

      const partnerId = clean(before.assignedPartnerID);
      if (partnerId === "") return;

      const resolvedNow =
        after.status === "resolved" && before.status !== "resolved";
      const removed = clean(after.assignedPartnerID) !== partnerId;

      if (!resolvedNow && !removed) return;

      const responseId = event.params.responseId;
      const reportId =
        clean(after.reportID) ||
        clean(before.reportID) ||
        responseId.substring(0, responseId.lastIndexOf("_"));

      const db = getFirestore();
      const partnerRef = db.collection("responders").doc(partnerId);

      await db.runTransaction(async (transaction) => {
        const snap = await transaction.get(partnerRef);
        if (!snap.exists) return;

        // Never unlock a partner who has since been sent somewhere else.
        if (snap.data().currentReportID !== reportId) return;

        transaction.update(partnerRef, {
          isAvailable: true,
          currentReportID: FieldValue.delete(),
        });
      });
    },
);
