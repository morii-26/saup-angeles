/**
 * Buddy system (police), LEGACY. Partner officers are NON-LOGIN profiles that
 * a police dispatcher could pair with a primary responder when dispatching.
 * New partner officers can no longer be created (the `createPartnerOfficer`
 * callable was removed); this file only keeps already-existing partners
 * consistent.
 *
 * A partner lives in `responders/{autoId}` next to the real responder
 * accounts, flagged `accountType: "partner"` + `isDummy: true`. There is no
 * Firebase Auth user behind it (the document id is NOT an auth uid), so it can
 * never sign in, never appears in session management, and never satisfies the
 * `isResponder()` rule in firestore.rules.
 *
 *  - releasePartnerOnResponseEnd  (trigger)   frees a partner when the incident
 *    they were paired on is resolved or they are removed from it. The
 *    responder mobile app only knows about the primary responder, so without
 *    this the partner would stay locked (isAvailable: false) forever.
 */

const {onDocumentUpdated} = require("firebase-functions/v2/firestore");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

// Firestore triggers must run in the database's region (see audit_triggers.js).
const TRIGGER_OPTIONS = {region: "asia-southeast1"};

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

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
