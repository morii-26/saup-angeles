/**
 * Backup and restore of reports and audit logs.
 *
 * Who can do what:
 *   Super Admin : back up / restore REPORTS (reports + responses, every
 *                 station) and AUDIT LOGS. Can also see every backup.
 *   Dispatcher  : back up / restore REPORTS of their OWN station only
 *                 (reports and responses whose serviceID is theirs).
 *   Automatic   : daily_backup.js takes one backup per scope every day with
 *                 takeBackup() below (label "daily"), under the same rules.
 *
 * Why Cloud Functions and not the browser: firestore.rules forbid clients
 * from creating `responses`, from writing response-owned report fields and
 * from touching `audit_logs` after the fact. The Admin SDK is the only way to
 * put those documents back, so every rule below is enforced here.
 *
 * Where a backup lives: one NDJSON file in Cloud Storage
 * (backups/{scope}/{backupId}.ndjson), plus a small metadata document in
 * `backups/{backupId}` that the dashboards list. File layout, one JSON
 * value per line:
 *
 *   {"_":"header", ...}
 *   {"c":"reports","id":"<docId>","d":{...}}      (every document)
 *   {"_":"blob", ...}  {"_":"ref", ...}            (media manifest, v2)
 *   {"_":"footer","counts":{...},"media":{...}}   (written last)
 *
 * The footer lets a restore refuse a truncated or edited file.
 *
 * Media: the pictures, videos and other files that reports and responses
 * point at are copied INTO the backup (backup_media.js), not just linked:
 * the manifest rows say which record each file belongs to, and a restore
 * puts a deleted file back at its original path. Format 1 files (no media)
 * can still be restored.
 *
 * Restore rules:
 *   - "missing" mode only recreates documents that no longer exist.
 *   - "overwrite" mode also reverts documents that changed since the backup.
 *     A safety backup of the current state is taken first.
 *   - Audit logs are append-only evidence: they are ONLY ever recreated when
 *     missing, never overwritten, whatever the mode.
 *   - A dispatcher can never write a document outside their own station.
 *   - Identical documents are never rewritten (no needless trigger runs).
 */

"use strict";

const readline = require("readline");
const {adminHasPrivilege} = require("./admin_privileges");
const crypto = require("crypto");
const {once} = require("events");

const logger = require("firebase-functions/logger");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {
  getFirestore,
  FieldValue,
  FieldPath,
  Timestamp,
  GeoPoint,
  DocumentReference,
} = require("firebase-admin/firestore");
const {getStorage} = require("firebase-admin/storage");

const {appNowMs} = require("./app_clock");
const {AuditAction, AuditCategory} = require("./audit");
const media = require("./backup_media");
const mediaLogic = require("./backup_media_logic");

const FORMAT_VERSION = 2;
const READABLE_FORMATS = [1, 2];
const BACKUPS = "backups";

// What the UI calls a "part" and the collections behind it. A report is two
// collections since the incident/response split.
const PARTS = Object.freeze({
  reports: ["reports", "responses"],
  audits: ["audit_logs"],
});

const PAGE_SIZE = 500;
const RESTORE_CHUNK = 200;

// Written on every restored document, so a trigger (for example
// onReportCreated) can recognise a restore and skip its normal work.
const STAMP_FIELDS = ["restoredFromBackup", "restoredAt"];

// Fields a Cloud Function re-derives. They are ignored when deciding whether
// a document "changed", and an existing document keeps its current value.
const DERIVED_FIELDS = Object.freeze({reports: ["serviceStatuses"]});

const CALLABLE_OPTIONS = {timeoutSeconds: 540, memory: "1GiB"};

// How long a backup may keep starting NEW media copies. What is not copied
// in time is recorded as such and picked up by the next backup (copies are
// shared, so progress is never lost). The daily job passes a smaller budget
// because it handles every scope in one run.
const MEDIA_BUDGET_MS = 240 * 1000;

/**
 * @param {*} value Any value.
 * @return {string} The trimmed string, or "" when it is not a string.
 */
function clean(value) {
  return typeof value === "string" ? value.trim() : "";
}

// ----------------------------------------------------------------------------
// Firestore value <-> JSON
// ----------------------------------------------------------------------------

/**
 * Turns Firestore data into plain JSON. Timestamps, GeoPoints, document
 * references and bytes carry a `__t` tag so decode() can rebuild them.
 *
 * @param {*} value Any Firestore field value.
 * @return {*} A JSON-safe value.
 */
function encode(value) {
  if (value === null || value === undefined) return null;

  if (value instanceof Timestamp) {
    return {__t: "ts", s: value.seconds, n: value.nanoseconds};
  }

  if (value instanceof GeoPoint) {
    return {__t: "geo", lat: value.latitude, lng: value.longitude};
  }

  if (value instanceof DocumentReference) {
    return {__t: "ref", p: value.path};
  }

  if (value instanceof Uint8Array) {
    return {__t: "bytes", b: Buffer.from(value).toString("base64")};
  }

  if (Array.isArray(value)) return value.map(encode);

  if (typeof value === "number" && !Number.isFinite(value)) {
    return {__t: "num", v: String(value)};
  }

  if (typeof value === "object") {
    const out = {};

    for (const key of Object.keys(value)) out[key] = encode(value[key]);

    return out;
  }

  return value;
}

/**
 * The reverse of encode().
 *
 * @param {Object} db The Firestore instance (needed for references).
 * @param {*} value A JSON value produced by encode().
 * @return {*} The Firestore field value.
 */
function decode(db, value) {
  if (Array.isArray(value)) return value.map((v) => decode(db, v));

  if (value && typeof value === "object") {
    switch (value.__t) {
      case "ts":
        return new Timestamp(value.s, value.n);
      case "geo":
        return new GeoPoint(value.lat, value.lng);
      case "ref":
        return db.doc(value.p);
      case "bytes":
        return Buffer.from(value.b, "base64");
      case "num":
        return Number(value.v);
      default: {
        const out = {};

        for (const key of Object.keys(value)) {
          out[key] = decode(db, value[key]);
        }

        return out;
      }
    }
  }

  return value;
}

/**
 * JSON with sorted keys, so two equal documents always compare equal.
 *
 * @param {*} value An encoded value.
 * @return {string} The canonical JSON text.
 */
function canonical(value) {
  if (Array.isArray(value)) return `[${value.map(canonical).join(",")}]`;

  if (value && typeof value === "object") {
    const body = Object.keys(value)
        .sort()
        .map((k) => `${JSON.stringify(k)}:${canonical(value[k])}`)
        .join(",");

    return `{${body}}`;
  }

  return JSON.stringify(value);
}

/**
 * The comparison key of an encoded document: restore stamps and derived
 * fields are left out, so restoring never makes a document look "changed".
 *
 * @param {string} collection The collection name.
 * @param {Object} encoded The encoded document data.
 * @return {string} The comparison key.
 */
function comparable(collection, encoded) {
  const derived = DERIVED_FIELDS[collection] || [];
  const skip = new Set([...STAMP_FIELDS, ...derived]);
  const kept = {};

  for (const key of Object.keys(encoded || {})) {
    if (!skip.has(key)) kept[key] = encoded[key];
  }

  return canonical(kept);
}

// ----------------------------------------------------------------------------
// Who is calling, and what they may touch
// ----------------------------------------------------------------------------

/**
 * @param {Object} db The Firestore instance.
 * @param {Object} request The callable request.
 * @return {Promise<Object>} {kind, uid, name, serviceID, allowedParts}.
 */
async function resolveCaller(db, request) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "You must be signed in.");
  }

  const uid = request.auth.uid;

  const adminSnap = await db.collection("superAdmins").doc(uid).get();

  // The primary Super Admin, or a sub-role account holding "backups". A
  // backup holds reports and audit logs, so that privilege includes them.
  if (adminSnap.exists && adminHasPrivilege(adminSnap.data(), "backups")) {
    return {
      kind: "superAdmin",
      uid,
      name: clean(adminSnap.data().fullName),
      serviceID: "",
      allowedParts: ["reports", "audits"],
    };
  }

  const dispatcherSnap = await db.collection("dispatcher").doc(uid).get();

  if (dispatcherSnap.exists) {
    const d = dispatcherSnap.data();
    const serviceID = clean(d.serviceID) || clean(d.assignedAgencyID);

    if (serviceID === "") {
      throw new HttpsError(
          "failed-precondition",
          "No agency is assigned to your account.",
      );
    }

    return {
      kind: "dispatcher",
      uid,
      name: clean(d.fullName),
      serviceID,
      allowedParts: ["reports"],
    };
  }

  throw new HttpsError(
      "permission-denied",
      "Only a Super Admin or a dispatcher can use backups.",
  );
}

/**
 * Throws unless [caller] may use the backup described by [meta].
 *
 * @param {Object} caller The result of resolveCaller().
 * @param {Object} meta A `backups` document.
 */
function assertCanUse(caller, meta) {
  if (caller.kind === "superAdmin") return;

  if (meta.scope !== "dispatcher" || meta.serviceID !== caller.serviceID) {
    throw new HttpsError(
        "permission-denied",
        "That backup does not belong to your station.",
    );
  }
}

/**
 * @param {Object} db The Firestore instance.
 * @param {Object} caller The result of resolveCaller().
 * @param {string} backupId The backup id.
 * @return {Promise<Object>} The backup's metadata (with `id`).
 */
async function loadBackup(db, caller, backupId) {
  if (backupId === "" || backupId.includes("/")) {
    throw new HttpsError("invalid-argument", "A backup is required.");
  }

  const snap = await db.collection(BACKUPS).doc(backupId).get();

  if (!snap.exists) {
    throw new HttpsError("not-found", "That backup no longer exists.");
  }

  const meta = {...snap.data(), id: snap.id};

  assertCanUse(caller, meta);

  return meta;
}

/**
 * @param {Object} scope {scope, serviceID}.
 * @return {string} The folder / label used for the scope.
 */
function scopeKey(scope) {
  return scope.scope === "dispatcher" ? `station-${scope.serviceID}` : "system";
}

/**
 * The Firestore queries that make up [parts] for a scope.
 *
 * @param {Object} db The Firestore instance.
 * @param {Object} scope {scope, serviceID}.
 * @param {string[]} parts Any of "reports", "audits".
 * @return {Array<{collection: string, query: Object}>} One per collection.
 */
function sourcesFor(db, scope, parts) {
  const sources = [];

  for (const part of parts) {
    for (const collection of PARTS[part]) {
      const ref = db.collection(collection);

      sources.push({
        collection,
        query: scope.scope === "dispatcher" ?
          ref.where("serviceID", "==", scope.serviceID) :
          ref,
      });
    }
  }

  return sources;
}

// ----------------------------------------------------------------------------
// Writing a backup file
// ----------------------------------------------------------------------------

/**
 * Every document of a query, in pages, in document-id order.
 *
 * @param {Object} query A Firestore query.
 * @yield {Object} Each QueryDocumentSnapshot.
 */
async function* iterate(query) {
  let last = null;

  for (;;) {
    let page = query.orderBy(FieldPath.documentId()).limit(PAGE_SIZE);

    if (last) page = page.startAfter(last);

    const snap = await page.get();

    if (snap.empty) return;

    for (const doc of snap.docs) yield doc;

    if (snap.size < PAGE_SIZE) return;

    last = snap.docs[snap.docs.length - 1];
  }
}

/**
 * Takes a backup: streams the documents into Cloud Storage and records the
 * metadata document last, so a backup that is listed is always complete.
 *
 * @param {Object} args
 * @param {Object} args.db The Firestore instance.
 * @param {Object} args.caller The result of resolveCaller().
 * @param {Object} args.scope {scope, serviceID}.
 * @param {string[]} args.parts Any of "reports", "audits".
 * @param {string} args.label "manual", "pre_restore" or "daily".
 * @param {number=} args.mediaBudgetMs Time allowed for new media copies.
 * @param {number=} args.appMs What the shared app clock (system/appClock)
 *     reads now; read from Firestore when not given. It names the file and
 *     is stored as `appCreatedAt`, so a backup carries the dashboard clock's
 *     date and time. `createdAt` stays the real server time: it orders the
 *     backups and decides which automatic ones are pruned, and that must not
 *     change when somebody moves the dashboard clock.
 * @return {Promise<Object>} The metadata that was stored (with `id`).
 */
async function takeBackup({
  db,
  caller,
  scope,
  parts,
  label,
  mediaBudgetMs = MEDIA_BUDGET_MS,
  appMs,
}) {
  const bucket = getStorage().bucket();
  const ref = db.collection(BACKUPS).doc();
  const id = ref.id;
  const realMs = Date.now();
  const appMsNow = Number.isFinite(appMs) ?
    appMs : await appNowMs(db, realMs);
  const stamp = new Date(appMsNow).toISOString();
  const safeStamp = stamp.replace(/[:.]/g, "-");
  const storagePath = `${BACKUPS}/${scopeKey(scope)}/${id}.ndjson`;
  const filename = `saup-angeles-${scopeKey(scope)}-${safeStamp}.ndjson`;
  const token = crypto.randomUUID();
  const collections = parts.flatMap((p) => PARTS[p]);
  const counts = Object.fromEntries(collections.map((c) => [c, 0]));

  const file = bucket.file(storagePath);

  // Media lives on reports and responses only.
  const withMedia = parts.includes("reports");
  const prefixes = mediaLogic.allowedPrefixes(
      process.env.BACKUP_MEDIA_PREFIXES);
  const collector = withMedia ? media.createCollector(prefixes) : null;
  let archived = null;

  const out = file.createWriteStream({
    resumable: false,
    metadata: {
      contentType: "application/x-ndjson",
      contentDisposition: `attachment; filename="${filename}"`,
      metadata: {firebaseStorageDownloadTokens: token},
    },
  });

  const finished = new Promise((resolve, reject) => {
    out.on("finish", resolve);
    out.on("error", reject);
  });

  // A write error is reported when the stream is awaited below; this only
  // stops it from being flagged as an unhandled rejection in between.
  finished.catch(() => {});

  let bytes = 0;

  const writeLine = async (value) => {
    const line = `${JSON.stringify(value)}\n`;

    bytes += Buffer.byteLength(line);

    if (!out.write(line)) await once(out, "drain");
  };

  try {
    await writeLine({
      _: "header",
      format: FORMAT_VERSION,
      app: "saup-angeles",
      backupId: id,
      createdAt: stamp,
      realCreatedAt: new Date(realMs).toISOString(),
      scope: scope.scope,
      serviceID: scope.serviceID,
      parts,
      collections,
    });

    for (const {collection, query} of sourcesFor(db, scope, parts)) {
      for await (const doc of iterate(query)) {
        const data = doc.data();

        await writeLine({c: collection, id: doc.id, d: encode(data)});
        counts[collection] += 1;

        if (collector) collector.add(collection, doc.id, data);
      }
    }

    if (collector) {
      archived = await media.archiveMedia({
        bucket,
        scopeKey: scopeKey(scope),
        refs: collector.refs,
        prefixes,
        budgetMs: mediaBudgetMs,
      });

      for (const row of archived.blobRows) await writeLine(row);
      for (const row of archived.refRows) await writeLine(row);
    }

    await writeLine({
      _: "footer",
      counts,
      media: archived ? archived.summary : null,
    });

    out.end();
    await finished;
  } catch (err) {
    out.destroy();
    await file.delete({ignoreNotFound: true}).catch(() => {});
    logger.error("backup failed", {id, err: err.message});
    throw new HttpsError("internal", "The backup could not be completed.");
  }

  const meta = {
    scope: scope.scope,
    serviceID: scope.serviceID,
    parts,
    collections,
    counts,
    sizeBytes: bytes,
    storagePath,
    filename,
    label,
    formatVersion: FORMAT_VERSION,
    appCreatedAt: Timestamp.fromMillis(appMsNow),
    createdBy: caller.uid,
    createdByName: caller.name,
    createdByRole: caller.kind,
  };

  if (archived) {
    // The keys this backup needs, so shared copies are only ever deleted
    // when no backup refers to them. Written before the metadata document:
    // a listed backup always has it.
    const keysFile = mediaLogic.keysPath(scopeKey(scope), id);

    try {
      await bucket.file(keysFile).save(
          JSON.stringify({backupId: id, keys: archived.keys}),
          {resumable: false, contentType: "application/json"},
      );
    } catch (err) {
      await file.delete({ignoreNotFound: true}).catch(() => {});
      logger.error("backup media keys failed", {id, err: err.message});
      throw new HttpsError("internal", "The backup could not be completed.");
    }

    meta.mediaKeysPath = keysFile;
    meta.media = archived.summary;
    meta.mediaBytes = archived.summary.bytes;
  }

  await ref.set({...meta, createdAt: FieldValue.serverTimestamp()});

  return {...meta, id};
}

/**
 * @param {Object} db The Firestore instance.
 * @param {Object} request The callable request.
 * @param {Object} caller The result of resolveCaller().
 * @param {string} action An AuditAction value.
 * @param {string} backupId The backup the action is about.
 * @param {Object} metadata Extra details.
 */
async function auditBackup(db, request, caller, action, backupId, metadata) {
  const auditRef = db.collection("audit_logs").doc();
  const provider = request.auth.token.firebase &&
    request.auth.token.firebase.sign_in_provider;

  try {
    await auditRef.create({
      eventId: auditRef.id,
      action,
      category: AuditCategory.BACKUP,
      actorId: caller.uid,
      actorType: caller.kind,
      authType: provider || "unknown",
      source: "server",
      targetId: backupId,
      targetType: "backup",
      metadata: {actorName: caller.name, ...metadata},
      createdAt: FieldValue.serverTimestamp(),
    });
  } catch (err) {
    // The backup itself succeeded; never fail the caller over the log line.
    logger.error("backup audit write failed", {action, err: err.message});
  }
}

/**
 * @param {*} value The `parts` argument from the client.
 * @param {Object} caller The result of resolveCaller().
 * @return {string[]} The validated parts, in a fixed order.
 */
function checkParts(value, caller) {
  const asked = Array.isArray(value) ? value.map(clean) : [];
  const parts = Object.keys(PARTS).filter((p) => asked.includes(p));

  if (parts.length === 0) {
    throw new HttpsError("invalid-argument", "Choose what to back up.");
  }

  if (!parts.every((p) => caller.allowedParts.includes(p))) {
    throw new HttpsError(
        "permission-denied",
        "You can only back up and restore reports.",
    );
  }

  return parts;
}

// ----------------------------------------------------------------------------
// createBackup
// ----------------------------------------------------------------------------

exports.createBackup = onCall(CALLABLE_OPTIONS, async (request) => {
  const db = getFirestore();
  const caller = await resolveCaller(db, request);
  const parts = checkParts((request.data || {}).parts, caller);

  const scope = caller.kind === "dispatcher" ?
    {scope: "dispatcher", serviceID: caller.serviceID} :
    {scope: "superAdmin", serviceID: ""};

  const meta = await takeBackup({db, caller, scope, parts, label: "manual"});

  await auditBackup(db, request, caller, AuditAction.BACKUP_CREATED, meta.id, {
    parts,
    counts: meta.counts,
    sizeBytes: meta.sizeBytes,
    scope: meta.scope,
    serviceID: meta.serviceID,
  });

  return {id: meta.id, counts: meta.counts, sizeBytes: meta.sizeBytes};
});

// ----------------------------------------------------------------------------
// restoreBackup
// ----------------------------------------------------------------------------

/**
 * @param {Object} file A Cloud Storage file.
 * @return {Object} A readline interface over the file's lines.
 */
function linesOf(file) {
  return readline.createInterface({
    input: file.createReadStream(),
    crlfDelay: Infinity,
  });
}

/**
 * Reads the whole file once, WITHOUT touching Firestore, and checks it is
 * the backup it claims to be: header first, footer last, and the number of
 * documents per collection equal to the footer's counts.
 *
 * @param {Object} file A Cloud Storage file.
 * @param {Object} meta The backup's metadata document.
 * @return {Promise<Object>} {header, footer, hasMedia}.
 */
async function verifyFile(file, meta) {
  const seen = {};
  let header = null;
  let footer = null;
  let blobs = 0;
  let refs = 0;

  try {
    for await (const line of linesOf(file)) {
      if (line === "") continue;

      const row = JSON.parse(line);

      if (row._ === "header") {
        header = row;
      } else if (row._ === "footer") {
        footer = row;
      } else if (row._ === "blob") {
        blobs += 1;
      } else if (row._ === "ref") {
        refs += 1;
      } else if (row.c) {
        seen[row.c] = (seen[row.c] || 0) + 1;
      }
    }
  } catch (err) {
    throw new HttpsError(
        "failed-precondition",
        "The backup file could not be read.",
    );
  }

  const broken = new HttpsError(
      "failed-precondition",
      "The backup file is incomplete or damaged, so nothing was restored.",
  );

  if (!header || !footer) throw broken;
  if (!READABLE_FORMATS.includes(header.format)) throw broken;
  if (header.backupId !== meta.id) throw broken;

  // The media manifest must be whole too: a damaged one would silently
  // restore only some of the files.
  if (footer.media) {
    if (blobs !== footer.media.blobs || refs !== footer.media.refs) {
      throw broken;
    }
  }

  for (const collection of header.collections) {
    if ((seen[collection] || 0) !== (footer.counts[collection] || 0)) {
      throw broken;
    }
  }

  return {header, footer, hasMedia: Boolean(footer.media) && refs > 0};
}

/**
 * @param {Object} caller The result of resolveCaller().
 * @param {Object} row One document line of the file.
 * @return {boolean} False for a document the caller may not write.
 */
function inScope(caller, row) {
  if (caller.kind === "superAdmin") return true;

  return clean(row.d && row.d.serviceID) === caller.serviceID;
}

/**
 * @param {string} id A response id ({reportID}_{service}).
 * @param {Object} data The response's data.
 * @return {string} The report the response belongs to.
 */
function reportIdOfResponse(id, data) {
  return clean(data && data.reportID) || id.substring(0, id.lastIndexOf("_"));
}

/**
 * Applies a backup file to Firestore (or, with dryRun, only counts what
 * would happen).
 *
 * @param {Object} args
 * @param {Object} args.db The Firestore instance.
 * @param {Object} args.file The Cloud Storage file.
 * @param {Object} args.meta The backup's metadata document.
 * @param {Object} args.caller The result of resolveCaller().
 * @param {string[]} args.collections The collections to restore.
 * @param {string} args.mode "missing" or "overwrite".
 * @param {boolean} args.dryRun True to change nothing.
 * @return {Promise<Object>} Counts per collection.
 */
async function applyFile({db, file, meta, caller, collections, mode, dryRun}) {
  const stats = {};

  for (const c of collections) {
    stats[c] = {
      total: 0,
      missing: 0,
      changed: 0,
      unchanged: 0,
      written: 0,
      skipped: 0,
      orphaned: 0,
      failed: 0,
    };
  }

  const writer = dryRun ? null : db.bulkWriter();

  // Reports that exist, or will exist after this run. A response is only
  // restored when its report is one of them.
  const knownReports = new Set();

  let chunk = [];
  let chunkCollection = null;

  const flush = async () => {
    if (chunk.length === 0) return;

    const rows = chunk;
    const collection = chunkCollection;
    const s = stats[collection];

    chunk = [];

    const refs = rows.map((r) => db.collection(collection).doc(r.id));
    const snaps = await db.getAll(...refs);

    // Audit logs are evidence: only ever recreated, never overwritten.
    const overwrite = mode === "overwrite" && collection !== "audit_logs";

    const plan = [];

    rows.forEach((row, i) => {
      s.total += 1;

      if (!inScope(caller, row)) {
        s.skipped += 1;
        return;
      }

      const snap = snaps[i];

      if (collection === "reports" && snap.exists) knownReports.add(row.id);

      if (!snap.exists) {
        s.missing += 1;
        plan.push({row, ref: refs[i], existing: null});
        if (collection === "reports") knownReports.add(row.id);
        return;
      }

      const same = comparable(collection, encode(snap.data())) ===
        comparable(collection, row.d);

      if (same) {
        s.unchanged += 1;
        return;
      }

      s.changed += 1;

      if (overwrite) plan.push({row, ref: refs[i], existing: snap.data()});
    });

    // A response whose report is gone would be an orphan: leave it out.
    let toWrite = plan;

    if (collection === "responses") {
      const parents = new Map();

      for (const item of plan) {
        if (item.existing) continue;

        const reportId = reportIdOfResponse(item.row.id, item.row.d);

        if (!knownReports.has(reportId)) parents.set(reportId, null);
      }

      if (parents.size > 0) {
        const ids = [...parents.keys()];
        const found = await db.getAll(
            ...ids.map((id) => db.collection("reports").doc(id)),
        );

        found.forEach((snap, i) => {
          if (snap.exists) knownReports.add(ids[i]);
        });
      }

      toWrite = plan.filter((item) => {
        if (item.existing) return true;

        const parent = reportIdOfResponse(item.row.id, item.row.d);
        const ok = knownReports.has(parent);

        if (!ok) {
          s.orphaned += 1;
          s.missing -= 1;
        }

        return ok;
      });
    }

    if (dryRun) return;

    const pending = [];

    for (const {row, ref, existing} of toWrite) {
      const data = decode(db, row.d);

      for (const field of STAMP_FIELDS) delete data[field];

      // An existing document keeps whatever a Cloud Function derived.
      for (const field of DERIVED_FIELDS[collection] || []) {
        if (existing && existing[field] !== undefined) {
          data[field] = existing[field];
        } else if (existing) {
          delete data[field];
        }
      }

      data.restoredFromBackup = meta.id;
      data.restoredAt = FieldValue.serverTimestamp();

      const write = existing ? writer.set(ref, data) : writer.create(ref, data);

      pending.push(
          write.then(
              () => {
                s.written += 1;
              },
              (err) => {
                // ALREADY_EXISTS: created by someone since we looked.
                if (!existing && err.code === 6) {
                  s.skipped += 1;
                  return;
                }

                s.failed += 1;
                logger.error("restore write failed", {
                  path: ref.path,
                  err: err.message,
                });
              },
          ),
      );
    }

    await writer.flush();
    await Promise.all(pending);
  };

  for await (const line of linesOf(file)) {
    if (line === "") continue;

    const row = JSON.parse(line);

    if (!row.c || !collections.includes(row.c)) continue;

    if (
      chunk.length > 0 &&
      (chunkCollection !== row.c || chunk.length >= RESTORE_CHUNK)
    ) {
      await flush();
    }

    chunkCollection = row.c;
    chunk.push(row);
  }

  await flush();

  if (writer) await writer.close();

  return stats;
}

exports.restoreBackup = onCall(CALLABLE_OPTIONS, async (request) => {
  const db = getFirestore();
  const caller = await resolveCaller(db, request);
  const data = request.data || {};

  const mode = clean(data.mode) || "missing";
  const dryRun = data.dryRun === true;

  if (!["missing", "overwrite"].includes(mode)) {
    throw new HttpsError("invalid-argument", "Unknown restore mode.");
  }

  const meta = await loadBackup(db, caller, clean(data.backupId));
  const parts = checkParts(data.parts, caller).filter((p) =>
    meta.parts.includes(p),
  );

  if (parts.length === 0) {
    throw new HttpsError(
        "invalid-argument",
        "That backup does not contain what you chose to restore.",
    );
  }

  const collections = parts.flatMap((p) => PARTS[p]);
  const file = getStorage().bucket().file(meta.storagePath);

  const [exists] = await file.exists();

  if (!exists) {
    throw new HttpsError(
        "not-found",
        "The backup file is missing from storage.",
    );
  }

  // Refuse a damaged file before a single document is touched.
  const verified = await verifyFile(file, meta);

  // Overwriting can revert newer work, so keep a way back: snapshot what is
  // there now (reports only; audit logs are never overwritten).
  let safetyBackupId = null;

  if (!dryRun && mode === "overwrite" && parts.includes("reports")) {
    const safety = await takeBackup({
      db,
      caller,
      scope: {scope: meta.scope, serviceID: meta.serviceID},
      parts: ["reports"],
      label: "pre_restore",
    });

    safetyBackupId = safety.id;
  }

  const stats = await applyFile({
    db,
    file,
    meta,
    caller,
    collections,
    mode,
    dryRun,
  });

  // The pictures and videos: put back what is gone, report the rest.
  if (verified.hasMedia && parts.includes("reports")) {
    const manifest = await media.readManifest(linesOf(file));

    stats.media = await media.restoreMedia({
      bucket: getStorage().bucket(),
      scopeKey: scopeKey(meta),
      backupId: meta.id,
      manifest,
      collections,
      prefixes: mediaLogic.allowedPrefixes(process.env.BACKUP_MEDIA_PREFIXES),
      mode,
      dryRun,
    });
  }

  if (!dryRun) {
    await auditBackup(
        db,
        request,
        caller,
        AuditAction.BACKUP_RESTORED,
        meta.id,
        {parts, mode, stats, safetyBackupId, scope: meta.scope},
    );
  }

  return {dryRun, mode, parts, stats, safetyBackupId};
});

// ----------------------------------------------------------------------------
// getBackupDownloadUrl / deleteBackup
// ----------------------------------------------------------------------------

/**
 * Every Cloud Storage file that belongs to a backup (not the shared media
 * copies, which other backups may still need).
 *
 * @param {Object} bucket The default Storage bucket.
 * @param {Object} meta The backup's metadata document.
 * @return {Promise<void>} Resolves when they are deleted.
 */
async function removeBackupFiles(bucket, meta) {
  const key = scopeKey(meta);
  const paths = [
    meta.storagePath,
    mediaLogic.keysPath(key, meta.id),
    mediaLogic.bundlePath(key, meta.id),
  ];

  for (const path of paths) {
    if (path) await bucket.file(path).delete({ignoreNotFound: true});
  }
}

/**
 * Deletes the shared media copies of a scope that no remaining backup needs.
 * Careful by design: if any backup's key list cannot be read, nothing is
 * deleted.
 *
 * @param {Object} db The Firestore instance.
 * @param {Object} scope {scope, serviceID}.
 * @return {Promise<Object>} {deleted, kept} or {skipped: true}.
 */
async function gcMediaPool(db, scope) {
  const bucket = getStorage().bucket();
  const snap = await db.collection(BACKUPS)
      .where("scope", "==", scope.scope)
      .where("serviceID", "==", scope.serviceID)
      .get();

  const keep = new Set();

  for (const doc of snap.docs) {
    const path = doc.get("mediaKeysPath");

    if (!path) continue;

    try {
      const [buffer] = await bucket.file(path).download();

      for (const key of JSON.parse(buffer.toString("utf8")).keys || []) {
        keep.add(key);
      }
    } catch (err) {
      logger.warn("media gc skipped", {backup: doc.id, err: err.message});

      return {skipped: true};
    }
  }

  return media.pruneMediaPool({bucket, scopeKey: scopeKey(scope), keep});
}

exports.getBackupDownloadUrl = onCall(CALLABLE_OPTIONS, async (request) => {
  const db = getFirestore();
  const caller = await resolveCaller(db, request);
  const data = request.data || {};
  const backupId = clean(data.backupId);
  const meta = await loadBackup(db, caller, backupId);

  const bucket = getStorage().bucket();
  const file = bucket.file(meta.storagePath);
  const [exists] = await file.exists();

  if (!exists) {
    throw new HttpsError("not-found", "The backup file is missing.");
  }

  // A bundle (documents + pictures + videos) when the backup has media and
  // the caller asked for it; the plain documents file otherwise.
  const wantsBundle = clean(data.format) === "zip" &&
    Boolean(meta.media) && meta.media.archived > 0;

  let target = file;
  let filename = meta.filename || `${meta.id}.ndjson`;
  let storagePath = meta.storagePath;

  if (wantsBundle) {
    const key = scopeKey(meta);

    storagePath = mediaLogic.bundlePath(key, meta.id);
    target = bucket.file(storagePath);
    filename = filename.replace(/\.ndjson$/, "") + ".zip";

    const [built] = await target.exists();

    if (!built) {
      const manifest = await media.readManifest(linesOf(file));

      try {
        await media.buildBundle({
          bucket,
          scopeKey: key,
          meta,
          mainFile: file,
          manifest,
          destination: target,
          token: crypto.randomUUID(),
        });
      } catch (err) {
        if (err.code === "bundle_too_large") {
          throw new HttpsError(
              "failed-precondition",
              "This backup's pictures and videos are too large to download " +
              "as one file. You can still restore from it.",
          );
        }

        logger.error("backup bundle failed", {id: meta.id, err: err.message});
        throw new HttpsError("internal", "The download could not be built.");
      }
    }
  }

  const [info] = await target.getMetadata();
  const token = ((info.metadata || {}).firebaseStorageDownloadTokens || "")
      .split(",")[0];

  if (token === "") {
    throw new HttpsError("internal", "This backup cannot be downloaded.");
  }

  await auditBackup(
      db,
      request,
      caller,
      AuditAction.BACKUP_DOWNLOADED,
      meta.id,
      {
        scope: meta.scope,
        serviceID: meta.serviceID,
        format: wantsBundle ? "zip" : "ndjson",
      },
  );

  const encodedPath = encodeURIComponent(storagePath);

  return {
    url: `https://firebasestorage.googleapis.com/v0/b/${bucket.name}/o/` +
      `${encodedPath}?alt=media&token=${token}`,
    filename,
    format: wantsBundle ? "zip" : "ndjson",
  };
});

exports.deleteBackup = onCall(CALLABLE_OPTIONS, async (request) => {
  const db = getFirestore();
  const caller = await resolveCaller(db, request);
  const backupId = clean((request.data || {}).backupId);
  const meta = await loadBackup(db, caller, backupId);

  await removeBackupFiles(getStorage().bucket(), meta);
  await db.collection(BACKUPS).doc(meta.id).delete();

  // Shared media copies go once nothing else needs them. A failure here
  // only leaves copies behind for the next cleanup; the backup is deleted.
  if (meta.mediaKeysPath) {
    await gcMediaPool(db, {scope: meta.scope, serviceID: meta.serviceID})
        .catch((err) => logger.error("media gc failed", {err: err.message}));
  }

  await auditBackup(db, request, caller, AuditAction.BACKUP_DELETED, meta.id, {
    scope: meta.scope,
    serviceID: meta.serviceID,
    counts: meta.counts || {},
  });

  return {deleted: true};
});

// Exported for tests.
exports._internals = {
  resolveCaller,
  auditBackup,
  encode,
  decode,
  canonical,
  comparable,
  inScope,
  applyFile,
  verifyFile,
  takeBackup,
  scopeKey,
  removeBackupFiles,
  gcMediaPool,
  BACKUPS,
};
