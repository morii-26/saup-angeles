"use strict";

/**
 * Super Admin tools that find Angeles City emergency stations through
 * Google Places API (New) and import them into `emergencyServices`.
 *
 *  - discoverEmergencyStations: read-only. Calls Google, returns candidates
 *    annotated with the existing station each one probably duplicates.
 *  - importDiscoveredStations: writes. Creates new stations and/or links a
 *    Google place to an existing one, in one transaction.
 *
 * Setup (once):
 *   firebase functions:secrets:set GOOGLE_PLACES_API_KEY
 * Restrict that key to "Places API (New)" in Google Cloud. Cloud Functions
 * have no fixed IP, so restrict by API, not by IP or referrer.
 */

const {defineSecret} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getFirestore, FieldValue, GeoPoint, Timestamp} =
  require("firebase-admin/firestore");

const {adminHasPrivilege} = require("./admin_privileges");
const {
  AuditAction,
  AuditCategory,
  resolveActor,
  resolveAuthType,
} = require("./audit");
const {discoverPlaces} = require("./places_client");
const logic = require("./places_discovery_logic");

const GOOGLE_PLACES_API_KEY = defineSecret("GOOGLE_PLACES_API_KEY");

const PRIVILEGE = "stations_management";
const COOLDOWN_MS = 45 * 1000;

// counters/stationIdSequence = {ACMS: 7, ACPO: 12, ACFS: 4}: the highest
// number ever handed out per prefix. Server-only (counters/* is closed in
// firestore.rules).
const SEQUENCE_DOC = "stationIdSequence";

/**
 * Only a Super Admin who may manage stations can call these (same test as
 * `adminCan('stations_management')` in firestore.rules).
 *
 * @param {Object} request The callable request.
 * @param {FirebaseFirestore.Firestore} db Firestore.
 * @return {Promise<string>} The caller's uid.
 */
async function requireStationsAdmin(request, db) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in first.");
  }

  const snapshot = await db.collection("superAdmins")
      .doc(request.auth.uid).get();

  if (!snapshot.exists || !adminHasPrivilege(snapshot.data(), PRIVILEGE)) {
    throw new HttpsError(
        "permission-denied",
        "You are not allowed to manage emergency services.",
    );
  }

  return request.auth.uid;
}

/**
 * @param {Object} data A station document's data.
 * @param {string} id Its document ID.
 * @return {Object} The flat shape findExistingMatch() expects.
 */
function toExisting(data, id) {
  const loc = data.location;

  return {
    id: id,
    name: typeof data.name === "string" ? data.name : "",
    type: data.type,
    placeId: typeof data.placeId === "string" ? data.placeId : "",
    latitude: loc && typeof loc.latitude === "number" ? loc.latitude : null,
    longitude: loc && typeof loc.longitude === "number" ? loc.longitude : null,
  };
}

/**
 * Google calls cost money, so a run is refused while another started less
 * than COOLDOWN_MS ago (double-clicks, two admins at once).
 *
 * @param {FirebaseFirestore.Firestore} db Firestore.
 * @param {string} uid The caller.
 * @return {Promise<void>} Resolves when the run may start.
 */
async function claimRun(db, uid) {
  const ref = db.collection("system").doc("placesDiscovery");

  await db.runTransaction(async (tx) => {
    const snapshot = await tx.get(ref);
    const last = snapshot.exists && snapshot.data().lastRunAt;
    const elapsed = last ? Date.now() - last.toMillis() : Infinity;

    if (elapsed < COOLDOWN_MS) {
      const wait = Math.ceil((COOLDOWN_MS - elapsed) / 1000);

      throw new HttpsError(
          "resource-exhausted",
          `A discovery run just started. Try again in ${wait} seconds.`,
      );
    }

    tx.set(ref, {lastRunAt: Timestamp.now(), lastRunBy: uid}, {merge: true});
  });
}

exports.discoverEmergencyStations = onCall(
    {secrets: [GOOGLE_PLACES_API_KEY], timeoutSeconds: 120},
    async (request) => {
      const db = getFirestore();
      const uid = await requireStationsAdmin(request, db);

      const apiKey = GOOGLE_PLACES_API_KEY.value();

      if (!apiKey) {
        throw new HttpsError(
            "failed-precondition",
            "GOOGLE_PLACES_API_KEY is not configured.",
        );
      }

      await claimRun(db, uid);

      let result;

      try {
        result = await discoverPlaces({
          apiKey: apiKey,
          fetchImpl: fetch,
          plan: logic.buildSearchPlan(),
        });
      } catch (error) {
        console.error("Places discovery failed", error.status, error.message);

        if (error.status === 400 || error.status === 403) {
          throw new HttpsError(
              "failed-precondition",
              "Google rejected the request. Check that Places API (New) " +
              "is enabled, billing is on, and the key is allowed to use " +
              `it. (${error.message})`,
          );
        }

        throw new HttpsError(
            "unavailable",
            "Could not reach Google Places. Try again shortly.",
        );
      }

      const snapshot = await db.collection("emergencyServices").get();
      const existing = snapshot.docs.map((d) => toExisting(d.data(), d.id));
      const {candidates, dropped} =
        logic.buildCandidates(result.found.values(), existing);

      return {
        candidates: candidates,
        stats: {
          requests: result.requests,
          returned: result.found.size,
          droppedClosed: dropped.closed,
          droppedOutsideBounds: dropped.outsideBounds,
          droppedUnrecognised: dropped.unrecognised,
        },
        warnings: result.failures.map(
            (f) => `${f.label}: ${f.message}`,
        ).slice(0, 10),
      };
    },
);

/**
 * @param {Object} outcome Result row.
 * @return {Object} The row, with defaults for the app.
 */
function outcomeRow(outcome) {
  return {stationId: "", message: "", ...outcome};
}

exports.importDiscoveredStations = onCall(
    {timeoutSeconds: 60},
    async (request) => {
      const db = getFirestore();
      const uid = await requireStationsAdmin(request, db);

      const rawItems = request.data && request.data.items;

      if (!Array.isArray(rawItems) || rawItems.length === 0) {
        throw new HttpsError("invalid-argument", "Nothing to import.");
      }

      if (rawItems.length > logic.MAX_IMPORT_ITEMS) {
        throw new HttpsError(
            "invalid-argument",
            `Import at most ${logic.MAX_IMPORT_ITEMS} stations at a time.`,
        );
      }

      // Imported stations start inactive unless the admin says otherwise:
      // an active station with no dispatcher account can still be picked
      // for new reports.
      const isActive = request.data.isActive === true;
      const batchId = db.collection("system").doc().id;
      const outcomes = [];
      const valid = [];

      for (const raw of rawItems) {
        const checked = logic.validateImportItem(raw);

        if (checked.ok) {
          valid.push(checked.item);
        } else {
          outcomes.push(outcomeRow({
            placeId: raw && typeof raw.placeId === "string" ? raw.placeId : "",
            status: "failed",
            message: checked.message,
          }));
        }
      }

      await db.runTransaction(async (tx) => {
        // Re-read inside the transaction: the preview may be minutes old and
        // another admin may have imported the same place since.
        const snapshot = await tx.get(db.collection("emergencyServices"));
        const seqRef = db.collection("counters").doc(SEQUENCE_DOC);
        const seqSnapshot = await tx.get(seqRef);
        const docs = new Map(snapshot.docs.map((d) => [d.id, d.data()]));
        const used = new Set([...docs.keys()].map((id) => id.toUpperCase()));
        // Never go back below a number that was handed out before, even if
        // that station was deleted or its ID was changed since.
        let sequence = logic.bumpSequence(
            seqSnapshot.exists ? seqSnapshot.data() : {}, used,
        );
        const byPlaceId = new Map();

        for (const [id, data] of docs) {
          if (typeof data.placeId === "string" && data.placeId) {
            byPlaceId.set(data.placeId, id);
          }
        }

        const writes = [];
        const txOutcomes = [];

        for (const item of valid) {
          const already = byPlaceId.get(item.placeId);

          if (item.action === "create") {
            if (already) {
              txOutcomes.push(outcomeRow({
                placeId: item.placeId,
                status: "skipped",
                stationId: already,
                message: `Already imported as ${already}.`,
              }));
              continue;
            }

            const prefix = logic.STATION_ID_PREFIX[item.type];
            const stationId = item.stationId ||
              logic.allocateStationId(
                  item.type, used, Number(sequence[prefix]) || 0,
              );

            if (!stationId) {
              txOutcomes.push(outcomeRow({
                placeId: item.placeId,
                status: "failed",
                message: "No free Station ID left for this department.",
              }));
              continue;
            }

            if (used.has(stationId)) {
              txOutcomes.push(outcomeRow({
                placeId: item.placeId,
                status: "failed",
                message: `Station ID ${stationId} is already in use.`,
              }));
              continue;
            }

            used.add(stationId);
            sequence = logic.bumpSequence(sequence, [stationId]);
            byPlaceId.set(item.placeId, stationId);
            writes.push({
              kind: "create",
              ref: db.collection("emergencyServices").doc(stationId),
              data: {
                name: item.name,
                type: item.type,
                address: item.address,
                contactNumber: item.contactNumber,
                isActive: isActive,
                location: new GeoPoint(item.latitude, item.longitude),
                placeId: item.placeId,
                source: logic.DISCOVERED_SOURCE,
                googlePlace: {
                  ...logic.googlePlaceFields(item),
                  lastSyncedAt: FieldValue.serverTimestamp(),
                },
                importBatchId: batchId,
                // The audit trigger reads this (the Admin SDK write has no
                // end-user auth context).
                createdBy: uid,
                createdAt: FieldValue.serverTimestamp(),
              },
            });
            txOutcomes.push(outcomeRow({
              placeId: item.placeId,
              status: "created",
              stationId: stationId,
              message: item.contactNumber ?
                "" : "Created without a contact number. Add one before " +
                "activating.",
            }));
            continue;
          }

          // action === "link"
          const target = docs.get(item.linkStationId);

          if (!target) {
            txOutcomes.push(outcomeRow({
              placeId: item.placeId,
              status: "failed",
              message: `Station ${item.linkStationId} no longer exists.`,
            }));
            continue;
          }

          if (already && already !== item.linkStationId) {
            txOutcomes.push(outcomeRow({
              placeId: item.placeId,
              status: "failed",
              message: `This place is already linked to ${already}.`,
            }));
            continue;
          }

          const plan = logic.planLinkUpdate(target, item);

          if (!plan.ok) {
            txOutcomes.push(outcomeRow({
              placeId: item.placeId,
              status: "failed",
              message: plan.message,
            }));
            continue;
          }

          const update = {...plan.update};

          if (update.location) {
            update.location = new GeoPoint(
                update.location.latitude, update.location.longitude,
            );
          }

          byPlaceId.set(item.placeId, item.linkStationId);
          writes.push({
            kind: "link",
            ref: db.collection("emergencyServices").doc(item.linkStationId),
            data: {
              ...update,
              "googlePlace.primaryType": item.primaryType,
              "googlePlace.websiteUri": item.websiteUri,
              "googlePlace.lastSyncedAt": FieldValue.serverTimestamp(),
              "updatedAt": FieldValue.serverTimestamp(),
            },
          });
          txOutcomes.push(outcomeRow({
            placeId: item.placeId,
            status: "linked",
            stationId: item.linkStationId,
            message: plan.filled.length > 0 ?
              `Filled blank: ${plan.filled.join(", ")}.` : "",
          }));
        }

        for (const w of writes) {
          if (w.kind === "create") tx.create(w.ref, w.data);
          else tx.update(w.ref, w.data);
        }

        if (writes.some((w) => w.kind === "create")) {
          tx.set(seqRef, sequence, {merge: true});
        }

        outcomes.push(...txOutcomes);
      });

      return {batchId, outcomes};
    },
);

/**
 * Changes the Station ID (the document ID) of a station that was added with
 * Discover Stations.
 *
 * A Station ID is copied into dispatcher accounts, responders, teams,
 * shifts, reports and responses, and one response document is even named
 * after it, so it can only change while NOTHING points at it. The station
 * must also be inactive, so no new report can be routed to it while the
 * document is being moved. Both rules are checked inside one transaction.
 *
 * The station is moved by creating the new document and deleting the old
 * one (the Admin SDK bypasses the "no client deletes" rule). The old ID is
 * kept in `previousStationIds` and is never handed out again by the
 * allocator. The change is logged in `audit_logs` (emergency_service.
 * id_changed) in the same transaction.
 */
exports.changeDiscoveredStationId = onCall(
    {timeoutSeconds: 60},
    async (request) => {
      const db = getFirestore();
      const uid = await requireStationsAdmin(request, db);
      const data = request.data || {};
      const checked = logic.validateStationIdChange(data.oldId, data.newId);

      if (!checked.ok) {
        throw new HttpsError("invalid-argument", checked.message);
      }

      const {oldId, newId} = checked;
      const stations = db.collection("emergencyServices");
      const oldRef = stations.doc(oldId);
      const newRef = stations.doc(newId);
      const seqRef = db.collection("counters").doc(SEQUENCE_DOC);
      const auditRef = db.collection("audit_logs").doc();

      // Who did it, looked up before the transaction (the audit entry is
      // written INSIDE it, so a station can never be renamed without a log).
      const [actor, authType] = await Promise.all([
        resolveActor(uid, db),
        resolveAuthType(uid),
      ]);

      await db.runTransaction(async (tx) => {
        const oldSnapshot = await tx.get(oldRef);

        if (!oldSnapshot.exists) {
          throw new HttpsError(
              "not-found", `Station ${oldId} no longer exists.`,
          );
        }

        const old = oldSnapshot.data();

        if (old.source !== logic.DISCOVERED_SOURCE) {
          throw new HttpsError(
              "failed-precondition",
              "Only stations added with Discover Stations can have their " +
              "Station ID changed.",
          );
        }

        if (old.isActive !== false) {
          throw new HttpsError(
              "failed-precondition",
              "Deactivate the station before changing its Station ID, so no " +
              "new report is routed to it meanwhile.",
          );
        }

        // Case-insensitive: ACMS-04 and acms-04 must never coexist.
        const all = await tx.get(stations);
        const clash = all.docs.find(
            (d) => d.id !== oldId && d.id.toUpperCase() === newId,
        );

        if (clash) {
          throw new HttpsError(
              "already-exists",
              `Station ID ${newId} is already used by another station.`,
          );
        }

        const hits = await Promise.all(
            logic.STATION_REFERENCES.map(async ([collection, field]) => {
              const found = await tx.get(
                  db.collection(collection).where(field, "==", oldId).limit(1),
              );

              return found.empty ? null : `${collection}.${field}`;
            }),
        );
        const blockers = [...new Set(hits.filter(Boolean))];

        if (blockers.length > 0) {
          throw new HttpsError(
              "failed-precondition",
              `${oldId} is already in use (${blockers.join(", ")}), so its ` +
              "Station ID can no longer be changed. Create a new station " +
              "instead.",
          );
        }

        const seqSnapshot = await tx.get(seqRef);
        const sequence = logic.bumpSequence(
            seqSnapshot.exists ? seqSnapshot.data() : {}, [oldId, newId],
        );

        tx.create(newRef, {
          ...old,
          previousStationIds: [...(old.previousStationIds || []), oldId],
          // The audit trigger skips documents created by a rename.
          idChangedFrom: oldId,
          idChangedBy: uid,
          idChangedAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
        tx.delete(oldRef);
        tx.set(seqRef, sequence, {merge: true});
        tx.create(auditRef, {
          eventId: auditRef.id,
          action: AuditAction.EMERGENCY_SERVICE_ID_CHANGED,
          category: AuditCategory.EMERGENCY_SERVICE,
          actorId: uid,
          actorType: actor.actorType,
          authType: authType,
          source: "server",
          targetId: newId,
          targetType: "emergency_service",
          metadata: {
            actorName: actor.name,
            oldId: oldId,
            newId: newId,
            name: typeof old.name === "string" ? old.name : "",
            serviceType: typeof old.type === "string" ? old.type : "",
          },
          createdAt: FieldValue.serverTimestamp(),
        });
      });

      console.log("Station ID changed", {from: oldId, to: newId, by: uid});

      return {oldId, newId};
    },
);

module.exports.requireStationsAdmin = requireStationsAdmin;
