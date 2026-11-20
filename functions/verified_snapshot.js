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
 *   Lifecycle lock: a report's copy is written exactly once, when the report
 *   is CREATED (verified or not), and is never replaced: not by a later
 *   profile edit, not by the reporter's later verification, not when the
 *   report is accepted, dispatched or resolved. Clients cannot write the
 *   field (firestore.rules) and stampReportOnce refuses to overwrite it.
 *   4. Every later edit of an approved profile appends one more snapshot
 *      (source "profile_edit", see onUserProfileEdited). Reports filed AFTER
 *      the edit are stamped from it; reports filed BEFORE it keep the copy
 *      they already have, because stampReportOnce never overwrites.
 *
 * Only identity fields are copied (name, contact number, address, email on
 * the users-side snapshot) plus the profile picture. Medical data is never
 * read.
 *
 *   5. The profile picture is FROZEN with the rest: each snapshot copies the
 *      picture file into `profileSnapshots/{uid}/{snapshotId}.{ext}` (see
 *      profile_photo_archive.js) and records `photoPath`, so a reporter who
 *      later replaces or deletes their picture cannot change what an earlier
 *      report or verification shows.
 *
 *   6. A report's picture is captured AT CREATION, per report
 *      (`report_{id}` / `creation_{id}`), from the live account, so it is the
 *      last picture on file before the incident, not an older snapshot's. If
 *      the profile was saved after the report was created (user.updatedAt >
 *      the report's create time) the live picture is not used: the newest
 *      snapshot taken before the report is, or no picture.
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

const {detectProfileEdit, millisOf} = require("./profile_edit_logic");
const {archiveProfilePhoto} = require("./profile_photo_archive");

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

// Mirrors ReporterAccount.photoFields in the Dart app: the first one with
// text is the profile picture.
const PHOTO_FIELDS = [
  "profileURL",
  "profileUrl",
  "photoURL",
  "photoUrl",
  "profilePictureURL",
  "profilePictureUrl",
  "profilePicture",
  "profileImageUrl",
  "avatarUrl",
];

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
 * @return {Object} fullName, name parts, contactNumber, email, address and
 *     `photoSource` (the stored picture value, "" for none).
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
    photoSource: text(user, PHOTO_FIELDS),
  };
}

/**
 * Freezes the picture for the snapshot [snapshotKey] and returns the fields
 * to add to it. Never throws (see archiveProfilePhoto).
 *
 * @param {string} uid The reporter.
 * @param {string} snapshotKey Id of the snapshot being written.
 * @param {Object} identity From identityOf().
 * @return {Promise<Object>} photoCaptured, photoPath, photoSource and,
 *     when a picture was not copied, photoCaptureError.
 */
function capturePhoto(uid, snapshotKey, identity) {
  return archiveProfilePhoto({
    uid,
    snapshotKey,
    rawPhoto: identity.photoSource,
  });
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
    // When the reporter last edited the profile this copy was taken from.
    // Null for snapshots taken at verification (no edit involved).
    profileUpdatedAt: snapshot.profileUpdatedAt || null,
    // Where the copy came from (verification / profile_edit / legacy) and
    // when it was written onto the report.
    source: snapshot.source || "verification",
    lockedAt: Timestamp.now(),
    // The frozen picture. Snapshots taken before this existed carry none of
    // these, which the dashboards read as "no saved picture".
    ...photoFieldsOf(snapshot),
  };
}

/**
 * The picture fields of a snapshot, as they are copied onto a report.
 * `photoCaptured` is only set when the capture actually ran, so an old
 * snapshot (no capture) stays distinguishable from "captured, no picture".
 *
 * @param {Object} snapshot A snapshot document's fields.
 * @return {Object} photoCaptured, photoPath (and photoSource) or {}.
 */
function photoFieldsOf(snapshot) {
  if (snapshot.photoCaptured !== true) return {};

  return {
    photoCaptured: true,
    photoPath: snapshot.photoPath || null,
    photoSource: snapshot.photoSource || "",
    // Why the copy failed, so a missing photoPath is explained on the report.
    ...(snapshot.photoCaptureError ?
      {photoCaptureError: snapshot.photoCaptureError} : {}),
  };
}

/**
 * The copy for a report filed by an account that is NOT verified (yet): the
 * profile exactly as it is at the moment of filing. There is no
 * `verifiedSnapshots` document behind it, so the id is derived from the
 * report. Being verified later does not replace it.
 *
 * @param {string} reportId The report being created.
 * @param {Object} user The `users` document's fields.
 * @param {Object=} photo Result of capturePhoto() for this report.
 * @return {?Object} The `reporterSnapshot` map, or null when the profile has
 *     no name, contact number or address to lock.
 */
function creationCopyOf(reportId, user, photo) {
  const identity = identityOf(user);
  if (!identity.fullName && !identity.contactNumber && !identity.address) {
    return null;
  }

  const updatedMs = millisOf(user.updatedAt);
  const now = Timestamp.now();

  return {
    snapshotID: `creation_${reportId}`,
    fullName: identity.fullName,
    contactNumber: identity.contactNumber,
    address: identity.address,
    verifiedAt: null,
    capturedAt: now,
    profileUpdatedAt: updatedMs === null ?
      null : Timestamp.fromMillis(updatedMs),
    source: "creation",
    lockedAt: now,
    ...photoFieldsOf(photo || {}),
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
    // The best available: the picture as it is now (there is no earlier one).
    ...(await capturePhoto(uid, "legacy", identity)),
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
 * Whether the live profile no longer matches a snapshot (the reporter edited
 * it and the edit trigger has not written its snapshot yet).
 *
 * @param {Object} snapshot A snapshot document's fields.
 * @param {Object} identity The live identity from identityOf().
 * @return {boolean} True when name, contact number, address or the picture
 *     differ. A snapshot taken before pictures were captured has no
 *     `photoSource` to compare, so it is only stale for a picture when the
 *     profile has one.
 */
function snapshotIsStale(snapshot, identity) {
  return ["fullName", "contactNumber", "address", "photoSource"]
      .some((key) => (snapshot[key] || "") !== (identity[key] || ""));
}

/**
 * Builds the snapshot document written when an approved profile is edited.
 *
 * @param {Object} after The `users` document after the edit.
 * @param {Object} identity The live identity from identityOf().
 * @param {string[]} changed Readable names of what changed.
 * @param {Object=} photo Result of capturePhoto() for this snapshot.
 * @return {Object} The `verifiedSnapshots` document's fields.
 */
function profileEditSnapshot(after, identity, changed, photo) {
  const updatedMs = millisOf(after.updatedAt);

  return {
    ...identity,
    // The approval this profile is still under, not the edit time.
    verifiedAt: after.verifiedAt || Timestamp.now(),
    verifiedBy: typeof after.verifiedBy === "string" ? after.verifiedBy : "",
    profileUpdatedAt: updatedMs === null ?
      Timestamp.now() : Timestamp.fromMillis(updatedMs),
    capturedAt: FieldValue.serverTimestamp(),
    source: "profile_edit",
    changed,
    ...(photo || {}),
  };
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
    // The picture the Super Admin approved, frozen with the rest.
    ...(await capturePhoto(uid, event.id, identity)),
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
 * Whether the reporter's live profile was saved AFTER the report was created.
 * The reporter app bumps `updatedAt` on every profile save, so when it is
 * later than the report the live picture may be one the reporter chose
 * after filing, and must not be frozen onto the report.
 *
 * @param {Object} user The `users` document's fields.
 * @param {?number} createdMs When the report was created (epoch ms).
 * @return {boolean} True when the profile post-dates the report.
 */
function profileChangedAfter(user, createdMs) {
  const updated = millisOf((user || {}).updatedAt);
  return updated !== null && createdMs !== null && updated > createdMs;
}

/**
 * Picks the picture fields a report keeps, given a fresh copy of the live
 * picture taken at creation and the picture of the snapshot the rest of the
 * report copy comes from.
 *
 *   - a fresh archived copy always wins: it is the picture on the account at
 *     filing, even when an older snapshot has a different (or the same-URL,
 *     since overwritten) one;
 *   - when the fresh copy failed but the stored picture value is the one the
 *     snapshot already archived, that archived copy is reused;
 *   - otherwise the report records "captured, no picture" rather than keep an
 *     older picture that is no longer the account's.
 *
 * @param {Object} fresh Result of capturePhoto() at report creation.
 * @param {Object=} snapshotData The snapshot document's fields, if any.
 * @return {Object} photoCaptured, photoPath, photoSource.
 */
function choosePhoto(fresh, snapshotData) {
  if (fresh.photoPath) return fresh;

  const archived = (snapshotData || {}).photoPath;
  const archivedSource = (snapshotData || {}).photoSource || "";

  if (archived && fresh.photoSource && archivedSource === fresh.photoSource) {
    return {
      photoCaptured: true,
      photoPath: archived,
      photoSource: archivedSource,
    };
  }

  return fresh;
}

/**
 * The newest snapshot taken at or before [createdMs]: the last picture the
 * reporter had on file before the incident, for when the live profile has
 * been saved again since.
 *
 * @param {string} uid The reporter.
 * @param {number} createdMs When the report was created (epoch ms).
 * @return {Promise<?Object>} That snapshot's fields, or null.
 */
async function snapshotBefore(uid, createdMs) {
  const found = await getFirestore().collection("users").doc(uid)
      .collection(SNAPSHOTS)
      .where("capturedAt", "<=", Timestamp.fromMillis(createdMs))
      .orderBy("capturedAt", "desc")
      .limit(1)
      .get();

  return found.empty ? null : found.docs[0].data();
}

/**
 * The picture fields to freeze onto a new report: the last picture on the
 * account up to the moment the report was created, never a later one.
 *
 * @param {Object} args
 * @param {string} args.uid The reporter.
 * @param {string} args.reportId The report being created.
 * @param {Object} args.user The live `users` document's fields.
 * @param {?number} args.createdMs When the report was created (epoch ms).
 * @param {Object=} args.snapshotData Snapshot the report copy is built from.
 * @return {Promise<Object>} photoCaptured, photoPath, photoSource.
 */
async function photoForReport({uid, reportId, user, createdMs, snapshotData}) {
  if (profileChangedAfter(user, createdMs)) {
    // The live picture may post-date the report: use what was archived
    // before it, or record no picture, but never the newer one.
    const earlier = await snapshotBefore(uid, createdMs);
    logger.info("profile saved after report; using pre-report picture",
        {uid, reportId, found: Boolean(earlier)});

    return {
      photoCaptured: true,
      photoPath: (earlier && earlier.photoPath) || null,
      photoSource: (earlier && earlier.photoSource) || "",
    };
  }

  const fresh = await capturePhoto(uid, `report_${reportId}`, identityOf(user));
  return choosePhoto(fresh, snapshotData);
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

  // The server's own creation time: the line the picture must not cross.
  const createdMs = event.data.createTime ?
    event.data.createTime.toMillis() : millisOf(report.createdAt);

  const user = userDoc.data();
  let snapshot = await latestSnapshot(uid, user);

  if (!snapshot) {
    // Not verified yet. Lock the profile as it is NOW, at creation, so a
    // later edit (or the later verification) cannot change this report.
    const photo = await photoForReport({
      uid,
      reportId: event.params.reportId,
      user,
      createdMs,
    });
    const copy = creationCopyOf(event.params.reportId, user, photo);
    if (copy) await stampReportOnce(event.data.ref, copy);
    return;
  }

  // The reporter may have edited their profile a moment before filing, so
  // the edit trigger could still be running. Take the snapshot here so this
  // report carries the latest details rather than the previous ones. The
  // trigger's own snapshot (a different id) is just one more audit entry.
  const identity = identityOf(user);
  // A snapshot with no picture capture (taken before pictures were frozen)
  // is refreshed too, so this report does not fall back to a live picture.
  if (identity.fullName &&
      (snapshotIsStale(snapshot.data, identity) ||
       snapshot.data.photoCaptured !== true)) {
    const id = `catchup_${event.id}`;
    const ref = getFirestore().collection("users").doc(uid)
        .collection(SNAPSHOTS).doc(id);

    try {
      await ref.create(profileEditSnapshot(
          user, identity, [], await capturePhoto(uid, id, identity)));
    } catch (err) {
      if (err.code !== 6) throw err; // 6 = ALREADY_EXISTS: a retry.
    }

    snapshot = {id, data: (await ref.get()).data()};
  }

  // Identity comes from the snapshot; the picture is re-captured for THIS
  // report. Reusing the snapshot's archived picture is not enough: when the
  // reporter replaces the file at the same URL, the stored value looks
  // unchanged, so the snapshot's older copy would be stamped.
  const photo = await photoForReport({
    uid,
    reportId: event.params.reportId,
    user,
    createdMs,
    snapshotData: snapshot.data,
  });

  await stampReportOnce(event.data.ref, {
    ...reportCopyOf(snapshot.id, snapshot.data),
    ...photoFieldsOf(photo),
  });
}

/**
 * Profile-edit trigger: an approved reporter changed their profile, so
 * append a new snapshot. It is NOT written onto any existing report.
 *
 * @param {Object} event The Firestore update event for `users/{userId}`.
 * @return {Promise<void>} Resolves when done.
 */
async function handleUserProfileEdited(event) {
  if (!event.data) return;

  const before = event.data.before.data() || {};
  const after = event.data.after.data() || {};
  const uid = event.params.userId;

  // The approval itself is onUserVerified's job; only edits made while the
  // account stays approved are handled here.
  if (!isApproved(before.verificationStatus) ||
      !isApproved(after.verificationStatus)) {
    return;
  }

  const edit = detectProfileEdit(before, after, identityOf);
  if (!edit.edited) return;

  const identity = identityOf(after);
  if (!identity.fullName) {
    logger.warn("edited profile has no name; no snapshot written", {uid});
    return;
  }

  // event.id is stable across retries, so a retried run reuses the document.
  const ref = getFirestore().collection("users").doc(uid)
      .collection(SNAPSHOTS).doc(event.id);

  try {
    await ref.create(profileEditSnapshot(
        after, identity, edit.changed,
        await capturePhoto(uid, event.id, identity)));
  } catch (err) {
    if (err.code !== 6) throw err; // 6 = ALREADY_EXISTS: a retry, carry on.
  }

  logger.info("profile edit snapshot written", {uid, changed: edit.changed});
}

exports.onUserVerified = onDocumentUpdated(
    {...TRIGGER_OPTIONS, document: "users/{userId}"},
    handleUserUpdated,
);

exports.onUserProfileEdited = onDocumentUpdated(
    {...TRIGGER_OPTIONS, document: "users/{userId}"},
    handleUserProfileEdited,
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
exports.creationCopyOf = creationCopyOf;
exports.photoFieldsOf = photoFieldsOf;
exports.PHOTO_FIELDS = PHOTO_FIELDS;
exports.stampReportOnce = stampReportOnce;
exports.latestSnapshot = latestSnapshot;
exports.handleUserUpdated = handleUserUpdated;
exports.handleUserProfileEdited = handleUserProfileEdited;
exports.snapshotIsStale = snapshotIsStale;
exports.handleReportCreated = handleReportCreated;
exports.profileChangedAfter = profileChangedAfter;
exports.choosePhoto = choosePhoto;
