/**
 * forwardReport: lets a dispatcher bring more responders into a live incident.
 * One call carries a LIST of targets, each a (service, station) pair:
 *
 *   - CROSS-DEPARTMENT target (service != the dispatcher's department): the
 *     incident gains that service, at the station chosen. Only the PRIMARY
 *     service's dispatcher may do this.
 *   - SAME-DEPARTMENT target (service == the dispatcher's department, a
 *     different station): the dispatcher's own station asks another station
 *     of its own department for help (Fire -> another Fire station). Any
 *     station that still has an open response on the incident may do this.
 *
 * The incident/response split means each target is a new
 * `responses/{id}` document, routed to the chosen station with status
 * `pending`. Incident details (description, location, priority, victims, the
 * reporter's snapshot, ...) live ONCE on `reports/{reportID}` and are not
 * copied: the target station reads them through its own response
 * (firestore.rules: dispatcherHasResponse). Neither write is allowed from a
 * browser (no client create on `responses`, and `secondaryServices` is
 * server-owned), hence this function.
 *
 * Response document ids:
 *   cross-department   responses/{reportID}_{service}
 *   same-department    responses/{reportID}_{service}_{agencyId}
 * The plain `{reportID}_{service}` id belongs to the first station of that
 * service on the incident (the primary, or the first forwarded service), so a
 * second station of the same service needs its own id. Nothing is overwritten:
 * every write is a `create`, and the whole batch (all responses, the
 * `secondaryServices` update, one audit entry per target) commits in a single
 * transaction, so it is all or nothing.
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

// A sane ceiling: a transaction holds a few documents per target.
const MAX_TARGETS = 10;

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

/**
 * The targets of a call: `data.targets` (a list of {serviceType, agencyId}),
 * or the older single `serviceType` + `agencyId` pair. Duplicates collapse.
 *
 * @param {Object} data The callable's request data.
 * @return {{service: string, agencyId: string}[]} The unique targets.
 */
function parseTargets(data) {
  const raw = Array.isArray(data.targets) ?
    data.targets :
    [{serviceType: data.serviceType, agencyId: data.agencyId}];

  if (raw.length === 0 || raw.length > MAX_TARGETS) {
    throw new HttpsError(
        "invalid-argument",
        `Choose between 1 and ${MAX_TARGETS} stations.`,
    );
  }

  const seen = new Set();
  const targets = [];

  for (const entry of raw) {
    const item = entry || {};
    const service = clean(item.serviceType);
    const agencyId = clean(item.agencyId);

    if (agencyId === "" || !SERVICES.includes(service)) {
      throw new HttpsError(
          "invalid-argument",
          "Each target needs a service and a station.",
      );
    }

    const key = `${service}/${agencyId}`;
    if (seen.has(key)) continue;

    seen.add(key);
    targets.push({service, agencyId});
  }

  return targets;
}

/**
 * The response document id for a target. The plain `{reportID}_{service}` id
 * is kept for the first station of a service; a further station of the same
 * service as the dispatcher's own gets the station appended.
 *
 * @param {string} reportId The report id.
 * @param {string} service The target's service.
 * @param {string} agencyId The target station.
 * @param {boolean} sameDepartment Whether this is a same-department forward.
 * @return {string} The response document id.
 */
function responseIdFor(reportId, service, agencyId, sameDepartment) {
  return sameDepartment ?
    `${reportId}_${service}_${agencyId}` :
    `${reportId}_${service}`;
}

exports.responseIdFor = responseIdFor;
exports.parseTargets = parseTargets;

exports.forwardReport = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "You must be signed in.");
  }

  const uid = request.auth.uid;
  const data = request.data || {};
  const reportId = clean(data.reportId);

  if (reportId === "") {
    throw new HttpsError("invalid-argument", "A report is required.");
  }

  const targets = parseTargets(data);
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

  // A station can't forward to itself.
  if (targets.some((t) => t.agencyId === stationId)) {
    throw new HttpsError(
        "invalid-argument",
        "You can't forward a report to your own station.",
    );
  }

  // Every target must exist, be of its service type and be active. Done
  // before the transaction so a bad station fails fast, with no writes.
  const agencies = await Promise.all(
      targets.map((t) => resolveAgency(db, t.service, t.agencyId)),
  );

  const reportRef = db.collection("reports").doc(reportId);
  const responses = db.collection("responses");
  const auditRefs = targets.map(() => db.collection("audit_logs").doc());
  const provider =
    request.auth.token.firebase && request.auth.token.firebase.sign_in_provider;

  return db.runTransaction(async (tx) => {
    // All reads before all writes.
    const plainRefs = new Map();
    const services = new Set([department, ...targets.map((t) => t.service)]);

    for (const service of services) {
      plainRefs.set(service, responses.doc(`${reportId}_${service}`));
    }

    const [reportSnap, byReport, ...plainSnaps] = await Promise.all([
      tx.get(reportRef),
      tx.get(responses.where("reportID", "==", reportId)),
      ...[...plainRefs.values()].map((ref) => tx.get(ref)),
    ]);

    if (!reportSnap.exists) {
      throw new HttpsError("not-found", "That report no longer exists.");
    }

    // Every response already on this incident, by document id. The query
    // finds them all; the plain-id reads cover older documents that predate
    // the `reportID` field.
    const existing = new Map();
    for (const doc of byReport.docs) existing.set(doc.id, doc.data());
    for (const snap of plainSnaps) {
      if (snap.exists) existing.set(snap.id, snap.data());
    }

    const report = reportSnap.data();

    // This dispatcher's own station's response, found by station rather than
    // by id (a forwarded station's id carries a suffix).
    let ownId = null;
    let own = null;

    for (const [id, response] of existing) {
      if (clean(response.serviceID) !== stationId) continue;

      // Prefer the response of the dispatcher's own department.
      if (own === null || clean(response.serviceType) === department) {
        ownId = id;
        own = response;
      }
    }

    if (own === null) {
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

    // The PRIMARY station: the incident's own service, handled here, and not
    // itself a forwarded response. (Older primaries have no `isPrimary`.)
    const isPrimary =
      own.isPrimary === true ||
      (own.forwarded !== true && clean(report.incidentType) === department);

    const stationsOnReport = new Set(
        [...existing.values()].map((r) => clean(r.serviceID)),
    );

    const writes = [];

    for (let i = 0; i < targets.length; i++) {
      const {service} = targets[i];
      const agency = agencies[i];
      const sameDepartment = service === department;

      if (!sameDepartment && !isPrimary) {
        throw new HttpsError(
            "permission-denied",
            "Only the primary service can forward this report to another " +
            "department.",
        );
      }

      const id = responseIdFor(reportId, service, agency.id, sameDepartment);

      if (stationsOnReport.has(agency.id)) {
        throw new HttpsError(
            "already-exists",
            `${agency.name || agency.id} already has this report.`,
        );
      }

      const taken = existing.get(id);

      if (taken) {
        const unrouted = taken.routingStatus === "unrouted";

        throw new HttpsError(
            "already-exists",
            unrouted ?
              `${service} is already on this report but has no station ` +
              "yet. Ask a Super Admin to re-route it." :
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
        forwardedKind: sameDepartment ? "same_department" : "cross_department",
        forwardedBy: uid,
        forwardedFromService: department,
        forwardedFromServiceID: stationId,
        forwardedFromResponseID: ownId,
        forwardedAt: FieldValue.serverTimestamp(),
      };

      if (distance !== null) response.serviceDistanceMeters = distance;

      writes.push({
        id,
        ref: responses.doc(id),
        response,
        agency,
        distance,
        service,
        sameDepartment,
      });

      // Two targets of one call must not share an id either (two stations of
      // one OTHER service would both want `{reportID}_{service}`).
      existing.set(id, response);
      stationsOnReport.add(agency.id);
    }

    for (const w of writes) tx.create(w.ref, w.response);

    // `secondaryServices` lists services, so only a service the incident did
    // not have is added; a same-department station adds none.
    const newServices = [
      ...new Set(writes.filter((w) => !w.sameDepartment).map((w) => w.service)),
    ];

    if (newServices.length > 0) {
      tx.update(reportRef, {
        secondaryServices: FieldValue.arrayUnion(...newServices),
      });
    }

    writes.forEach((w, i) => {
      tx.create(auditRefs[i], {
        eventId: auditRefs[i].id,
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
          toService: w.service,
          toStationId: w.agency.id,
          toStationName: w.agency.name,
          sameDepartment: w.sameDepartment,
          responseId: w.id,
          distanceMeters: w.distance,
        },
        createdAt: FieldValue.serverTimestamp(),
      });
    });

    const forwarded = writes.map((w) => ({
      serviceType: w.service,
      agencyId: w.agency.id,
      agencyName: w.agency.name,
      distanceMeters: w.distance,
      responseId: w.id,
      sameDepartment: w.sameDepartment,
    }));

    // The first target is also returned at the top level, for a client that
    // still reads the single-target shape.
    return {...forwarded[0], forwarded};
  });
});
