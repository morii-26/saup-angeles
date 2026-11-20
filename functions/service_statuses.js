/**
 * Cross-service status visibility.
 *
 * An incident (`reports/{reportID}`) can have one response per service
 * (`responses/{reportID}_{serviceType}`). firestore.rules only let a station's
 * dispatchers read THEIR OWN response, and rules cannot hide single fields, so
 * opening the responses to every dispatcher would also expose the other
 * services' notes and attachments.
 *
 * Instead, this trigger copies a small, non-sensitive summary of each response
 * onto the report document, which every involved dispatcher can already read
 * (and the dashboard already streams):
 *
 *   reports/{reportID}.serviceStatuses.{key} = {
 *     serviceType, status, isPrimary, serviceID, routingStatus,
 *     assignedResponderName, assignedPartnerName, updatedAt
 *   }
 *
 * {key} is the service type for the first station of a service
 * (`responses/{reportID}_{serviceType}`). A further station of the SAME
 * service (a same-department forward, `responses/{reportID}_{type}_{agency}`)
 * gets `{serviceType}_{agencyId}`, so it never overwrites the first one.
 *
 * Notes, attachments, ETA and responder ids are never copied. Clients cannot
 * write `serviceStatuses` (see responseOwnedReportFields in firestore.rules).
 */

const {onDocumentWritten} = require("firebase-functions/v2/firestore");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const SERVICE_STATUSES_FIELD = "serviceStatuses";

// Firestore triggers must run in the database's region (see audit_triggers.js).
const TRIGGER_OPTIONS = {region: "asia-southeast1"};

// Firestore's gRPC "NOT_FOUND" code: the report was deleted (or not created
// yet), so there is nothing to attach a summary to.
const NOT_FOUND = 5;

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * The service type of a response: its field, else the `{reportID}_{type}`
 * suffix of its document id.
 * @param {string} responseId The response document id.
 * @param {Object} data The response document data.
 * @return {string} The service type, or "".
 */
function serviceTypeOf(responseId, data) {
  const fromField = clean(data && data.serviceType);
  if (fromField !== "") return fromField;

  const cut = responseId.lastIndexOf("_");
  return cut === -1 ? "" : responseId.substring(cut + 1);
}

/**
 * The key of a response's entry in `serviceStatuses`: the bare service type
 * for the plain `{reportID}_{type}` response, else `{type}_{serviceID}` (with
 * anything Firestore would read as a field-path separator replaced).
 * @param {string} responseId The response document id.
 * @param {Object} data The response document data.
 * @param {string} reportId The report id.
 * @param {string} type The response's service type.
 * @return {string} The map key.
 */
function statusKeyOf(responseId, data, reportId, type) {
  if (responseId === `${reportId}_${type}`) return type;

  const station = clean(data && data.serviceID) || responseId;

  return `${type}_${station.replace(/[^A-Za-z0-9_-]/g, "_")}`;
}

/**
 * The public summary of a response. Deliberately a whitelist.
 * @param {string} responseId The response document id.
 * @param {Object} data The response document data.
 * @return {Object} The summary (without `updatedAt`).
 */
function summarise(responseId, data) {
  return {
    serviceType: serviceTypeOf(responseId, data),
    status: clean(data.status) || "pending",
    isPrimary: data.isPrimary === true,
    serviceID: clean(data.serviceID),
    routingStatus: clean(data.routingStatus),
    assignedResponderName: clean(data.assignedResponderName),
    assignedPartnerName: clean(data.assignedPartnerName),
  };
}

/**
 * @param {Object} a A summary.
 * @param {Object} b A summary.
 * @return {boolean} True when both hold the same values.
 */
function sameSummary(a, b) {
  return JSON.stringify(a) === JSON.stringify(b);
}

exports.syncServiceStatuses = onDocumentWritten(
    {...TRIGGER_OPTIONS, document: "responses/{responseId}"},
    async (event) => {
      if (!event.data) return;

      const responseId = event.params.responseId;
      const beforeSnap = event.data.before;
      const afterSnap = event.data.after;
      const before = beforeSnap && beforeSnap.exists ? beforeSnap.data() : null;
      const after = afterSnap && afterSnap.exists ? afterSnap.data() : null;

      const data = after || before;
      if (!data) return;

      const reportId =
        clean(data.reportID) ||
        responseId.substring(0, responseId.lastIndexOf("_"));
      const type = serviceTypeOf(responseId, data);
      if (reportId === "" || type === "") return;

      const path = `${SERVICE_STATUSES_FIELD}.` +
        statusKeyOf(responseId, data, reportId, type);
      let change;

      if (!after) {
        // The response was deleted (e.g. its report was deleted).
        change = {[path]: FieldValue.delete()};
      } else {
        const summary = summarise(responseId, after);

        // Notes, attachments and ETA writes are frequent and change none of
        // the summary: skip them rather than rewrite the report each time.
        if (before && sameSummary(summarise(responseId, before), summary)) {
          return;
        }

        change = {
          [path]: {...summary, updatedAt: FieldValue.serverTimestamp()},
        };
      }

      try {
        await getFirestore().collection("reports").doc(reportId).update(change);
      } catch (error) {
        if (error && error.code === NOT_FOUND) return;

        // Log the message only; let Cloud Functions retry nothing here, the
        // next response write refreshes the summary.
        console.error("syncServiceStatuses failed:", error && error.message);
      }
    },
);

exports.SERVICE_STATUSES_FIELD = SERVICE_STATUSES_FIELD;
exports.summarise = summarise;
exports.statusKeyOf = statusKeyOf;
exports.sameSummary = sameSummary;
