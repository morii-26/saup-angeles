"use strict";

const {HttpsError} = require("firebase-functions/v2/https");

/**
 * Looks up an emergency service and checks that it can be the agency of a
 * dispatcher in the given department.
 *
 * Call this from `createDispatcher` BEFORE creating the Auth user, so a bad
 * agency never leaves an orphan account behind.
 *
 * @param {FirebaseFirestore.Firestore} db The Admin SDK Firestore instance.
 * @param {string} department "medical", "police" or "fire".
 * @param {*} agencyId The `emergencyServices` document ID from the client.
 * @return {Promise<{id: string, name: string, location: *}>} The validated
 *     agency (location is a GeoPoint, or null).
 */
async function resolveAgency(db, department, agencyId) {
  if (typeof agencyId !== "string" || agencyId.trim().length === 0) {
    throw new HttpsError("invalid-argument", "Select an agency.");
  }

  const id = agencyId.trim();
  const snapshot = await db.collection("emergencyServices").doc(id).get();

  if (!snapshot.exists) {
    throw new HttpsError(
        "invalid-argument",
        "The selected agency does not exist.",
    );
  }

  const data = snapshot.data();

  if (data.type !== department) {
    throw new HttpsError(
        "invalid-argument",
        "The selected agency does not belong to that department.",
    );
  }

  if (data.isActive === false) {
    throw new HttpsError(
        "failed-precondition",
        "The selected agency is inactive.",
    );
  }

  return {
    id: id,
    name: typeof data.name === "string" ? data.name.trim() : "",
    // A GeoPoint, or null for legacy stations saved without one.
    location: data.location || null,
  };
}

module.exports = {resolveAgency};
