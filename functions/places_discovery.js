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
const {discoverPlaces} = require("./places_client");
const logic = require("./places_discovery_logic");

const GOOGLE_PLACES_API_KEY = defineSecret("GOOGLE_PLACES_API_KEY");

const PRIVILEGE = "stations_management";
const COOLDOWN_MS = 45 * 1000;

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
        const docs = new Map(snapshot.docs.map((d) => [d.id, d.data()]));
        const used = new Set([...docs.keys()].map((id) => id.toUpperCase()));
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

            const stationId = item.stationId ||
              logic.allocateStationId(item.type, used);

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
                source: "google_places",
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

        outcomes.push(...txOutcomes);
      });

      return {batchId, outcomes};
    },
);

module.exports.requireStationsAdmin = requireStationsAdmin;
