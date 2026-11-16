/**
 * Vehicle co-dispatch: dispatching one responder also dispatches the rest of
 * their vehicle's crew (see dispatchResponder in the dashboard's
 * firestore_responder_assignment_repository.dart). Crew members are locked
 * (isAvailable: false, currentReportID) and listed on the response in
 * `coResponderIDs`.
 *
 *  - releaseCoRespondersOnResponseEnd (trigger) frees them when the incident
 *    is resolved or they are removed from it. The responder mobile app only
 *    knows about the primary responder (`assignedTo`), and a crew member may
 *    not have an app at all, so without this they would stay locked
 *    (isAvailable: false) forever. Same job as releasePartnerOnResponseEnd
 *    does for a police partner.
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

/**
 * @param {*} value A `coResponderIDs` field.
 * @return {string[]} The ids, or [] when it is missing or malformed.
 */
function ids(value) {
  return Array.isArray(value) ?
    value.map(clean).filter((id) => id !== "") :
    [];
}

exports.releaseCoRespondersOnResponseEnd = onDocumentUpdated(
    {...TRIGGER_OPTIONS, document: "responses/{responseId}"},
    async (event) => {
      if (!event.data) return;

      const before = event.data.before.data() || {};
      const after = event.data.after.data() || {};

      const beforeIds = ids(before.coResponderIDs);
      if (beforeIds.length === 0) return;

      const resolvedNow =
        after.status === "resolved" && before.status !== "resolved";

      let toFree;

      if (resolvedNow) {
        // The incident is over: the whole crew goes free.
        toFree = beforeIds;
      } else {
        // A reassign or edit: only those no longer on the response. Anyone
        // who is now the primary, the partner, or still crew keeps their
        // lock (the dispatch transaction just set it).
        const keep = new Set([
          clean(after.assignedTo),
          clean(after.assignedPartnerID),
          ...ids(after.coResponderIDs),
        ]);

        toFree = beforeIds.filter((id) => !keep.has(id));
      }

      if (toFree.length === 0) return;

      const responseId = event.params.responseId;
      const reportId =
        clean(after.reportID) ||
        clean(before.reportID) ||
        responseId.substring(0, responseId.lastIndexOf("_"));

      const db = getFirestore();

      for (const id of toFree) {
        const ref = db.collection("responders").doc(id);

        await db.runTransaction(async (transaction) => {
          const snap = await transaction.get(ref);
          if (!snap.exists) return;

          // Never unlock someone who has since been sent somewhere else.
          if (snap.data().currentReportID !== reportId) return;

          transaction.update(ref, {
            isAvailable: true,
            currentReportID: FieldValue.delete(),
          });
        });
      }
    },
);
