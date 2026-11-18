/**
 * Verified-profile snapshots.
 *
 * Problem: the Dispatcher and Super Admin dashboards used to show a
 * reporter's name / contact number / address by reading the LIVE
 * `users/{uid}` profile, so a reporter who edited their profile after being
 * verified silently rewrote the details of every incident they had filed.
 *
 * Design:
 *   1. When an account becomes approved, onUserVerified writes an immutable
 *      copy of the identity fields to `users/{uid}/verifiedSnapshots/{id}`
 *      (append-only; firestore.rules forbid every client write). Each new
 *      approval (e.g. approved, un-approved, approved again) adds a new one.
 *   2. The latest snapshot is copied onto each report as
 *      `reports/{id}.reporterSnapshot`, ONCE and never overwritten:
 *        - reports filed by an already-verified user are stamped when they are
 *          created (stampReporterSnapshotOnCreate);
 *        - reports the user filed BEFORE being verified are stamped at the
 *          moment of verification (onUserVerified), with the details the Super
 *          Admin approved.
 *      The copy lives on the report so a dispatcher (who sees one station's
 *      reports) and the Super Admin both read it with no extra lookup.
 *   3. The dashboards prefer `reporterSnapshot` over the live profile (see
 *      lib/models/reporter_snapshot.dart).
 *
 * Only identity fields are copied (name, contact number, address, email on
 * the users-side snapshot). Medical data is never read.
 *
 * Writes use the Admin SDK and bypass security rules; clients cannot write
 * `reporterSnapshot` (serverOwnedReportFields) or `verifiedSnapshots`.
 */

const {
  onDocumentCreated,
  onDocumentUpdated,
} = require("firebase-functions/v2/firestore");
const {
  FieldValue,
  Timestamp,
  getFirestore,
} = require("firebase-admin/firestore");
const logger = require("firebase-functions/logger");

// Firestore triggers must run in the database's region.
const TRIGGER_OPTIONS = {region: "asia-southeast1"};

const SNAPSHOTS = "verifiedSnapshots";

// Reports stamped at the same time when a user is verified.
const STAMP_PARALLELISM = 10;

/**
 * Lenient read of `users.verificationStatus` (same rules as the Dart
 * VerificationStatusEnum.parse): "verified" and a legacy `true` are approved.
 *
 * @param {*} raw The stored value.
 * @return {boolean} True when the account is approved.
 */
function isApproved(raw) {
  if (raw === true) return true;
  if (typeof raw !== "string") return false;
  const v = raw.trim().toLowerCase();
  return v === "approved" || v === "verified";
}

/**
 * First non-blank string among [keys].
 *
 * @param {Object} data A document's fields.
 * @param {string[]} keys Field names, most preferred first.
 * @return {string} The trimmed text, or "".
 */
function text(data, keys) {
  for (const key of keys) {
    const v = data[key];
    if (typeof v === "string" && v.trim()) return v.trim();
  }
  return "";
}

// Mirrors ReporterAccount._addressPartGroups in the Dart app.
const ADDRESS_PART_GROUPS = [
  ["houseNumber", "unit"],
  ["street", "streetAddress", "addressLine1"],
  ["barangay"],
  ["city", "municipality"],
  ["province"],
];

/**
 * The profile address as one line (mirrors ReporterAccount.readAddress).
 *
 * @param {Object} data A `users` document's fields.
 * @return {string} The address, or "".
 */
function readAddress(data) {
  const join = (source) => {
    const parts = [];
    for (const group of ADDRESS_PART_GROUPS) {
      const value = text(source, group);
      if (value) parts.push(value);
    }
    return parts.join(", ");
  };

  const address = data.address;
  if (typeof address === "string" && address.trim()) return address.trim();

  if (address && typeof address === "object") {
    const parts = join(address);
    if (parts) return parts;
    const any = Object.values(address)
        .filter((v) => typeof v === "string" && v.trim())
        .map((v) => v.trim())
        .join(", ");
    if (any) return any;
  }

  return join(data);
}

/**
 * The identity fields of a `users` document that get locked.
 *
 * @param {Object} user A `users` document's fields.
 * @return {Object} fullName, name parts, contactNumber, email, address.
 */
function identityOf(user) {
  const firstName = text(user, ["firstName"]);
  const middleName = text(user, ["middleName"]);
  const lastName = text(user, ["lastName"]);
  const composed = [firstName, middleName, lastName]
      .filter(Boolean).join(" ");

  return {
    firstName,
    middleName,
    lastName,
    fullName: composed || text(user, ["fullName", "displayName", "name"]),
    contactNumber: text(user, ["contactNumber", "phoneNumber", "phone"]),
    email: text(user, ["email"]),
    address: readAddress(user),
  };
}

/**
 * The small copy embedded on a report (no email, no name parts).
 *
 * @param {string} snapshotID Id of the verifiedSnapshots document.
 * @param {Object} snapshot That document's fields.
 * @return {Object} The `reporterSnapshot` map.
 */
function reportCopyOf(snapshotID, snapshot) {
  return {
    snapshotID,
    fullName: snapshot.fullName || "",
    contactNumber: snapshot.contactNumber || "",
    address: snapshot.address || "",
    verifiedAt: snapshot.verifiedAt || snapshot.capturedAt || Timestamp.now(),
    capturedAt: snapshot.capturedAt || Timestamp.now(),
  };
}

/**
 * Writes `reporterSnapshot` onto a report unless it already has one. Done in
 * a transaction so two writers (the create trigger and the verification
 * backfill) can never overwrite each other: the first copy wins.
 *
 * @param {FirebaseFirestore.DocumentReference} reportRef The report.
 * @param {Object} copy The `reporterSnapshot` map.
 * @return {Promise<boolean>} True when this call wrote it.
 */
async function stampReportOnce(reportRef, copy) {
  const db = getFirestore();

  return db.runTransaction(async (tx) => {
    const doc = await tx.get(reportRef);
    if (!doc.exists || doc.get("reporterSnapshot")) return false;
    tx.update(reportRef, {reporterSnapshot: copy});
    return true;
  });
}

/**
 * The user's latest snapshot, creating a "legacy" one from the current
 * profile when an account was verified before snapshots existed. Returns null
 * when the account is not approved or has no usable identity.
 *
 * @param {string} uid The user id.
 * @param {Object} user The `users` document's fields.
 * @return {Promise<?{id: string, data: Object}>} The snapshot.
 */
async function latestSnapshot(uid, user) {
  if (!isApproved(user.verificationStatus)) return null;

  const db = getFirestore();
  const col = db.collection("users").doc(uid).collection(SNAPSHOTS);

  const latest = await col.orderBy("capturedAt", "desc").limit(1).get();
  if (!latest.empty) {
    const doc = latest.docs[0];
    return {id: doc.id, data: doc.data()};
  }

  const identity = identityOf(user);
  if (!identity.fullName) return null;

  const data = {
    ...identity,
    verifiedAt: user.verifiedAt || Timestamp.now(),
    verifiedBy: typeof user.verifiedBy === "string" ? user.verifiedBy : "",
    capturedAt: Timestamp.now(),
    source: "legacy",
  };

  // Fixed id + create(): a concurrent caller loses harmlessly and we re-read.
  try {
    await col.doc("legacy").create(data);
    return {id: "legacy", data};
  } catch (err) {
    const again = await col.orderBy("capturedAt", "desc").limit(1).get();
    if (again.empty) throw err;
    return {id: again.docs[0].id, data: again.docs[0].data()};
  }
}

/**
 * Stamps every report of [uid] that has no snapshot yet.
 *
 * @param {string} uid The reporter.
 * @param {Object} copy The `reporterSnapshot` map to write.
 * @return {Promise<number>} How many reports were stamped.
 */
async function stampExistingReports(uid, copy) {
  const db = getFirestore();
  const reports = await db.collection("reports")
      .where("userID", "==", uid).get();

  const todo = reports.docs.filter((d) => !d.get("reporterSnapshot"));
  let stamped = 0;

  for (let i = 0; i < todo.length; i += STAMP_PARALLELISM) {
    const results = await Promise.all(
        todo.slice(i, i + STAMP_PARALLELISM)
            .map((d) => stampReportOnce(d.ref, copy)));
    stamped += results.filter(Boolean).length;
  }

  return stamped;
}

/**
 * Approval trigger: snapshot the profile, then lock it onto the reporter's
 * earlier reports.
 *
 * @param {Object} event The Firestore update event for `users/{userId}`.
 * @return {Promise<void>} Resolves when done.
 */
async function handleUserUpdated(event) {
  const before = event.data.before.data() || {};
  const after = event.data.after.data() || {};
  const uid = event.params.userId;

  if (isApproved(before.verificationStatus) ||
      !isApproved(after.verificationStatus)) {
    return;
  }

  const identity = identityOf(after);
  if (!identity.fullName) {
    logger.warn("verified user has no name; no snapshot written", {uid});
    return;
  }

  const db = getFirestore();
  const data = {
    ...identity,
    verifiedAt: after.verifiedAt || Timestamp.now(),
    verifiedBy: typeof after.verifiedBy === "string" ? after.verifiedBy : "",
    capturedAt: FieldValue.serverTimestamp(),
    source: "verification",
  };

  // event.id is stable across retries, so a retried run reuses the document.
  const ref = db.collection("users").doc(uid)
      .collection(SNAPSHOTS).doc(event.id);

  try {
    await ref.create(data);
  } catch (err) {
    if (err.code !== 6) throw err; // 6 = ALREADY_EXISTS: a retry, carry on.
  }

  const saved = (await ref.get()).data();
  const stamped = await stampExistingReports(uid, reportCopyOf(ref.id, saved));

  logger.info("verified profile snapshot written", {uid, stamped});
}

/**
 * New-report trigger: a report filed by an already-verified user gets that
 * user's latest snapshot straight away.
 *
 * @param {Object} event The Firestore create event for `reports/{reportId}`.
 * @return {Promise<void>} Resolves when done.
 */
async function handleReportCreated(event) {
  const report = event.data.data() || {};
  const uid = typeof report.userID === "string" ? report.userID.trim() : "";
  if (!uid) return; // guest / SMS report: nobody to snapshot

  const userDoc = await getFirestore().collection("users").doc(uid).get();
  if (!userDoc.exists) return;

  const snapshot = await latestSnapshot(uid, userDoc.data());
  if (!snapshot) return; // not verified: stamped later, at verification

  await stampReportOnce(
      event.data.ref, reportCopyOf(snapshot.id, snapshot.data));
}

exports.onUserVerified = onDocumentUpdated(
    {...TRIGGER_OPTIONS, document: "users/{userId}"},
    handleUserUpdated,
);

exports.stampReporterSnapshotOnCreate = onDocumentCreated(
    {...TRIGGER_OPTIONS, document: "reports/{reportId}"},
    handleReportCreated,
);

// Exported for the unit tests and backfill_reporter_snapshots.js.
exports.isApproved = isApproved;
exports.identityOf = identityOf;
exports.readAddress = readAddress;
exports.reportCopyOf = reportCopyOf;
exports.stampReportOnce = stampReportOnce;
exports.latestSnapshot = latestSnapshot;
exports.handleUserUpdated = handleUserUpdated;
exports.handleReportCreated = handleReportCreated;
