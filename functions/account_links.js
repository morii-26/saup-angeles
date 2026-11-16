"use strict";

/**
 * One person, two roles: a staff member (dispatcher / Super Admin) who also
 * files reports as a citizen, and a citizen who is made a dispatcher.
 *
 * The model is ONE Firebase Auth identity (uid) that may hold a profile
 * document in more than one collection:
 *
 *   users/{uid}        the citizen profile      (mobile app, citizen portal)
 *   dispatcher/{uid}   the dispatcher profile   (web dashboard)
 *   superAdmins/{uid}  the Super Admin profile  (web dashboard)
 *
 * Each surface decides the role by which document exists, never by the
 * login: the dashboard lets in only a uid with a dispatcher / superAdmins
 * document, the citizen portal only a uid with a users document. Firestore
 * rules already evaluate each collection on its own, so a uid holding two
 * documents passes both sets of guards; nothing there had to change.
 *
 * Clients cannot write role documents (rules), so linking is done by these
 * Admin-SDK helpers.
 */

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {getAuth} = require("firebase-admin/auth");
const {getFirestore, FieldValue} = require("firebase-admin/firestore");

const db = getFirestore();

/**
 * The existing citizen account that may be given dashboard access, or null.
 *
 * Linking gives an existing login staff access, so it is only done when it is
 * certain the account belongs to the person the Super Admin named:
 *  - an Auth account exists for that email, and the email is VERIFIED (anyone
 *    can register a citizen account with someone else's address; an
 *    unverified one proves nothing);
 *  - it is a citizen (it has a users document) and is not disabled;
 *  - it is not already staff or a responder.
 * Anything else returns null, and the caller creates a separate dashboard
 * login with its own login code, as before.
 *
 * @param {string} email The dispatcher's contact email, lower-cased.
 * @return {Promise<?Object>} The Auth user record, or null.
 */
async function findLinkableCitizen(email) {
  let authUser;

  try {
    authUser = await getAuth().getUserByEmail(email);
  } catch (error) {
    if (error && error.code === "auth/user-not-found") return null;

    throw error;
  }

  if (!authUser.emailVerified || authUser.disabled) return null;

  const uid = authUser.uid;
  const [citizen, dispatcher, admin, responder] = await Promise.all([
    db.collection("users").doc(uid).get(),
    db.collection("dispatcher").doc(uid).get(),
    db.collection("superAdmins").doc(uid).get(),
    db.collection("responders").doc(uid).get(),
  ]);

  if (!citizen.exists) return null;

  if (dispatcher.exists || admin.exists || responder.exists) return null;

  return authUser;
}

/**
 * ensureCitizenProfile: a signed-in dispatcher or Super Admin asks for a
 * citizen profile, so the same login can file reports in the citizen portal.
 * The portal calls it when it finds no users/{uid} for a signed-in staff
 * account. Creates a minimal, UNVERIFIED users document from the staff
 * profile (never marked verified: identity verification is still done by a
 * Super Admin like for anyone else) and leaves an existing one untouched.
 */
exports.ensureCitizenProfile = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "You must be signed in.");
  }

  const uid = request.auth.uid;
  const userRef = db.collection("users").doc(uid);

  const [existing, dispatcher, admin] = await Promise.all([
    userRef.get(),
    db.collection("dispatcher").doc(uid).get(),
    db.collection("superAdmins").doc(uid).get(),
  ]);

  if (existing.exists) return {created: false};

  const isAdmin = admin.exists && admin.data().role === "superAdmin";
  const staff = isAdmin ? admin.data() : (dispatcher.exists ?
    dispatcher.data() : null);

  if (!staff) {
    throw new HttpsError(
        "failed-precondition",
        "Only dispatcher and Super Admin accounts can be given a citizen " +
        "profile this way. Citizens register in the app.",
    );
  }

  const fullName = typeof staff.fullName === "string" ?
    staff.fullName.trim() : "";
  const parts = fullName.split(" ").filter(Boolean);
  const lastName = parts.length > 1 ? parts[parts.length - 1] : "";
  const firstName = parts.length > 1 ? parts.slice(0, -1).join(" ") : fullName;

  // create() fails if a document appeared in the meantime: no overwrite.
  await userRef.create({
    firstName: firstName,
    lastName: lastName,
    fullName: fullName,
    email: typeof staff.email === "string" ? staff.email : "",
    phoneNumber: typeof staff.contactNumber === "string" ?
      staff.contactNumber : "",
    verificationStatus: "pending",
    createdVia: isAdmin ? "superAdmin" : "dispatcher",
    createdAt: FieldValue.serverTimestamp(),
  });

  return {created: true};
});

module.exports = {findLinkableCitizen};
