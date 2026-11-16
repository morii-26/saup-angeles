/**
 * forwardReport: lets the PRIMARY service's dispatcher add another service
 * (medical / police / fire) to a live incident, at a station they choose.
 *
 * The incident/response split means "forwarding" is two writes that must land
 * together, and neither is allowed from a browser (firestore.rules: no client
 * create on `responses`, and reports can't be edited to add services):
 *
 *   1. responses/{reportID}_{service}   the new per-service response, routed
 *                                       to the chosen station, status pending.
 *   2. reports/{reportID}.secondaryServices  gains the service.
 *
 * plus an audit entry saying which dispatcher forwarded it, from which
 * station, to which station. All three commit in one transaction.
 *
 * Reports.status is NOT touched: it is derived from the responses, and a new
 * pending response can only keep it where it is.
 */

"use strict";

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const {resolveAgency} = require("./agency");
const {AuditAction, AuditCategory} = require("./audit");

const SERVICES = ["medical", "police", "fire"];
const EARTH_RADIUS_METERS = 6371000;

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

/**
 * Great-circle distance, the same formula the web dialog uses to rank
 * stations, so the distance shown there matches the one stored here.
 *
 * @param {{latitude: number, longitude: number}} a A GeoPoint.
 * @param {{latitude: number, longitude: number}} b A GeoPoint.
 * @return {number} Distance in meters.
 */
function haversineMeters(a, b) {
  const rad = (deg) => (deg * Math.PI) / 180;
  const dLat = rad(b.latitude - a.latitude);
  const dLon = rad(b.longitude - a.longitude);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(rad(a.latitude)) *
      Math.cos(rad(b.latitude)) *
      Math.sin(dLon / 2) ** 2;

  return 2 * EARTH_RADIUS_METERS * Math.asin(Math.min(1, Math.sqrt(h)));
}

exports.forwardReport = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "You must be signed in.");
  }

  const uid = request.auth.uid;
  const data = request.data || {};
  const reportId = clean(data.reportId);
  const service = clean(data.serviceType);
  const agencyId = clean(data.agencyId);

  if (reportId === "" || agencyId === "" || !SERVICES.includes(service)) {
    throw new HttpsError(
        "invalid-argument",
        "A report, a service and a station are required.",
    );
  }

  const db = getFirestore();

  const dispatcherSnap = await db.collection("dispatcher").doc(uid).get();

  if (!dispatcherSnap.exists) {
    throw new HttpsError(
        "permission-denied",
        "Only dispatchers can forward a report.",
    );
  }

  const dispatcher = dispatcherSnap.data();
  const department = clean(dispatcher.department);
  const stationId = clean(dispatcher.assignedAgencyID);

  if (stationId === "") {
    throw new HttpsError(
        "failed-precondition",
        "No agency is assigned to your account.",
    );
  }

  // A service can't forward to itself (medical to another medical station).
  if (service === department) {
    throw new HttpsError(
        "invalid-argument",
        "Choose a different department than your own.",
    );
  }

  // The target must exist, be of that service type and be active.
  const agency = await resolveAgency(db, service, agencyId);

  const reportRef = db.collection("reports").doc(reportId);
  const ownRef = db.collection("responses").doc(`${reportId}_${department}`);
  const targetRef = db.collection("responses").doc(`${reportId}_${service}`);
  const auditRef = db.collection("audit_logs").doc();
  const provider =
    request.auth.token.firebase && request.auth.token.firebase.sign_in_provider;

  return db.runTransaction(async (tx) => {
    // All reads before all writes.
    const [reportSnap, ownSnap, targetSnap] = await Promise.all([
      tx.get(reportRef),
      tx.get(ownRef),
      tx.get(targetRef),
    ]);

    if (!reportSnap.exists) {
      throw new HttpsError("not-found", "That report no longer exists.");
    }

    const report = reportSnap.data();

    // Only the primary service forwards: the incident's own service, handled
    // at THIS dispatcher's station.
    if (clean(report.incidentType) !== department) {
      throw new HttpsError(
          "permission-denied",
          "Only the primary service can forward this report.",
      );
    }

    const own = ownSnap.exists ? ownSnap.data() : null;

    if (!own || clean(own.serviceID) !== stationId) {
      throw new HttpsError(
          "permission-denied",
          "This report is not handled by your station.",
      );
    }

    if (own.status === "resolved") {
      throw new HttpsError(
          "failed-precondition",
          "This response is already resolved.",
      );
    }

    if (targetSnap.exists) {
      const existing = targetSnap.data();
      const unrouted = existing.routingStatus === "unrouted";

      throw new HttpsError(
          "already-exists",
          unrouted ?
            `${service} is already on this report but has no station yet. ` +
            "Ask a Super Admin to re-route it." :
            `${service} is already involved in this report.`,
      );
    }

    const distance =
      report.location && agency.location ?
        Math.round(haversineMeters(report.location, agency.location)) :
        null;

    const response = {
      reportID: reportId,
      userID: clean(report.userID),
      serviceType: service,
      isPrimary: false,
      serviceID: agency.id,
      routingStatus: "routed",
      status: "pending",
      createdAt: FieldValue.serverTimestamp(),
      // Provenance, so a forwarded response is recognisable later.
      forwarded: true,
      forwardedBy: uid,
      forwardedFromService: department,
      forwardedFromServiceID: stationId,
      forwardedAt: FieldValue.serverTimestamp(),
    };

    if (distance !== null) response.serviceDistanceMeters = distance;

    tx.create(targetRef, response);

    tx.update(reportRef, {
      secondaryServices: FieldValue.arrayUnion(service),
    });

    tx.create(auditRef, {
      eventId: auditRef.id,
      action: AuditAction.REPORT_FORWARDED,
      category: AuditCategory.REPORT,
      actorId: uid,
      actorType: "dispatcher",
      authType: provider || "unknown",
      source: "server",
      targetId: reportId,
      targetType: "report",
      metadata: {
        actorName: clean(dispatcher.fullName),
        referenceNumber: clean(report.referenceNumber),
        fromService: department,
        fromStationId: stationId,
        fromStationName: clean(dispatcher.assignedAgencyName),
        toService: service,
        toStationId: agency.id,
        toStationName: agency.name,
        distanceMeters: distance,
      },
      createdAt: FieldValue.serverTimestamp(),
    });

    return {
      serviceType: service,
      agencyId: agency.id,
      agencyName: agency.name,
      distanceMeters: distance,
    };
  });
});
