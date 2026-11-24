/**
 * Firestore triggers that write server-side audit entries. They run with
 * auth context, so the actor is the real signed-in user and cannot be forged
 * by the client. Writes here use the Admin SDK and bypass security rules.
 */

const {
  onDocumentCreatedWithAuthContext,
  onDocumentUpdatedWithAuthContext,
} = require("firebase-functions/v2/firestore");
const {getFirestore} = require("firebase-admin/firestore");

const {
  AuditAction,
  AuditCategory,
  resolveEventActor,
  writeAudit,
  reportMetadata,
} = require("./audit");

// Firestore triggers must run in the same region as the database, which is
// asia-southeast1 for this project. This is deliberately NOT set globally:
// the callable functions (createResponder, ...) stay in the default region
// the Flutter app already calls.
const TRIGGER_OPTIONS = {region: "asia-southeast1"};

/**
 * Assigned responder UID on a raw report document, including the legacy
 * `responderID` field the dashboard still reads.
 *
 * @param {Object} data A raw `reports` document.
 * @return {string} The responder UID, or "".
 */
function assignedTo(data) {
  return (data && (data.assignedTo || data.responderID)) || "";
}

exports.auditReportUpdated = onDocumentUpdatedWithAuthContext(
    {...TRIGGER_OPTIONS, document: "reports/{reportId}"},
    async (event) => {
      if (!event.data) return;

      const before = event.data.before.data() || {};
      const after = event.data.after.data() || {};
      const reportId = event.params.reportId;

      const dispatched =
        assignedTo(after) !== "" && assignedTo(after) !== assignedTo(before);
      const reprioritised =
        Boolean(after.priority) && after.priority !== before.priority;

      // A dispatcher correcting a misreported fire type. Only a change between
      // two real values counts: a report first receiving its fireType (or
      // losing it) is not a correction.
      const fireTypeCorrected =
        Boolean(before.fireType) && Boolean(after.fireType) &&
        after.fireType !== before.fireType;

      if (!dispatched && !reprioritised && !fireTypeCorrected) return;

      const db = getFirestore();
      const actor = await resolveEventActor(event, undefined, db);
      const base = {
        category: AuditCategory.REPORT,
        actorId: actor.actorId,
        actorType: actor.actorType,
        authType: actor.authType,
        targetId: reportId,
        targetType: "report",
      };

      if (dispatched) {
        const responderId = assignedTo(after);
        const responderSnap =
          await db.collection("responders").doc(responderId).get();
        const responder = responderSnap.exists ? responderSnap.data() : {};

        await writeAudit(event, {
          ...base,
          action: AuditAction.REPORT_DISPATCH,
          metadata: reportMetadata(after, {
            responderId: responderId,
            responderName:
              after.assignedResponderName || responder.fullName || "",
            unitRole: responder.role || "",
            actorName: actor.actorName,
          }),
        }, {suffix: "dispatch", db});
      }

      if (reprioritised) {
        await writeAudit(event, {
          ...base,
          action: AuditAction.REPORT_PRIORITY_UPDATED,
          metadata: reportMetadata(after, {
            previousPriority: before.priority || null,
            actorName: actor.actorName,
          }),
        }, {suffix: "priority", db});
      }

      if (fireTypeCorrected) {
        await writeAudit(event, {
          ...base,
          action: AuditAction.REPORT_FIRE_TYPE_UPDATED,
          metadata: reportMetadata(after, {
            previousFireType: before.fireType,
            actorName: actor.actorName,
          }),
        }, {suffix: "firetype", db});
      }
    },
);

exports.auditResponderCreated = onDocumentCreatedWithAuthContext(
    {...TRIGGER_OPTIONS, document: "responders/{responderId}"},
    async (event) => {
      if (!event.data) return;

      const data = event.data.data() || {};

      // createResponder writes with the Admin SDK, so there is no end-user
      // auth context; it records the dispatcher in `createdBy`.
      const actor = await resolveEventActor(event, data.createdBy);

      await writeAudit(event, {
        action: AuditAction.RESPONDER_CREATED,
        category: AuditCategory.RESPONDER,
        actorId: actor.actorId,
        actorType: actor.actorType,
        authType: actor.authType,
        targetId: event.params.responderId,
        targetType: "responder",
        metadata: {
          responderCode: data.responderCode || "",
          unitRole: data.role || "",
          department: data.department || "",
          // "partner" = a non-login buddy-system profile (partner_officer.js).
          accountType: data.accountType || "primary",
          actorName: actor.actorName,
        },
      });
    },
);

exports.auditUserUpdated = onDocumentUpdatedWithAuthContext(
    {...TRIGGER_OPTIONS, document: "users/{userId}"},
    async (event) => {
      if (!event.data) return;

      const before = event.data.before.data() || {};
      const after = event.data.after.data() || {};

      // Only the transition to approved is an audited action. "verified" is
      // the word older documents used for the same state.
      const approved = ["approved", "verified"];
      if (
        !approved.includes(after.verificationStatus) ||
        approved.includes(before.verificationStatus)
      ) {
        return;
      }

      const reviewer = after.verifiedBy || after.reviewedBy;
      const actor = await resolveEventActor(event, reviewer);

      await writeAudit(event, {
        action: AuditAction.USER_VERIFIED,
        category: AuditCategory.USER_MANAGEMENT,
        actorId: actor.actorId,
        actorType: actor.actorType,
        authType: actor.authType,
        targetId: event.params.userId,
        targetType: "user",
        metadata: {
          previousStatus: before.verificationStatus || null,
          newStatus: "approved",
          actorName: actor.actorName,
        },
      });
    },
);

exports.auditEmergencyServiceCreated = onDocumentCreatedWithAuthContext(
    {...TRIGGER_OPTIONS, document: "emergencyServices/{serviceId}"},
    async (event) => {
      if (!event.data) return;

      const data = event.data.data() || {};

      // A Station ID change (changeDiscoveredStationId) re-creates the
      // document under its new ID. That is not a new station.
      if (data.idChangedFrom) return;

      const actor = await resolveEventActor(event, data.createdBy);

      await writeAudit(event, {
        action: AuditAction.EMERGENCY_SERVICE_CREATED,
        category: AuditCategory.EMERGENCY_SERVICE,
        actorId: actor.actorId,
        actorType: actor.actorType,
        authType: actor.authType,
        targetId: event.params.serviceId,
        targetType: "emergency_service",
        metadata: {
          name: data.name || "",
          serviceType: data.type || "",
          isActive: data.isActive !== false,
          actorName: actor.actorName,
        },
      });
    },
);
