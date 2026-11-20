/**
 * End to end test of the backup file: takeBackup() writes documents AND
 * media, verifyFile() accepts it (and rejects a damaged one), and the media
 * manifest restores what was deleted. Firebase packages are stubbed, the
 * code under test is the real backup.js. Run with: node --test
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("crypto");
const Module = require("module");

const {fakeBucket, BUCKET} = require("./fake_bucket");

const bucket = fakeBucket();

class Timestamp {}
class GeoPoint {}
class DocumentReference {}

const store = new Map(); // "collection/id" -> data

/** @param {string} name A collection. @return {Object} A fake query. */
function collection(name) {
  const make = (filters, after) => ({
    where: (field, op, value) => make([...filters, [field, value]], after),
    orderBy: () => make(filters, after),
    limit: () => make(filters, after),
    startAfter: (doc) => make(filters, doc.id),
    async get() {
      const docs = [...store.entries()]
          .filter(([k]) => k.startsWith(`${name}/`))
          .map(([k, data]) => ({
            id: k.slice(name.length + 1),
            data: () => data,
            get: (field) => data[field],
          }))
          .filter((d) => filters.every(([f, v]) => d.data()[f] === v))
          .sort((a, b) => (a.id < b.id ? -1 : 1))
          .filter((d) => after === null || d.id > after);

      return {empty: docs.length === 0, docs, size: docs.length};
    },
  });

  return {
    ...make([], null),
    doc: (id) => ({
      id: id || crypto.randomBytes(10).toString("hex"),
      async set(data) {
        store.set(`${name}/${this.id}`, data);
      },
    }),
  };
}

const db = {collection};

const stubs = {
  "firebase-functions/logger": {warn() {}, error() {}, info() {}},
  "firebase-functions/v2/https": {
    onCall: (a, b) => b || a,
    HttpsError: class extends Error {
      constructor(code, message) {
        super(message);
        this.code = code;
      }
    },
  },
  "firebase-admin/firestore": {
    getFirestore: () => db,
    FieldValue: {serverTimestamp: () => "SERVER_TIME", delete: () => "DELETE"},
    FieldPath: {documentId: () => "__name__"},
    Timestamp,
    GeoPoint,
    DocumentReference,
  },
  "firebase-admin/storage": {getStorage: () => ({bucket: () => bucket})},
  "./audit": {
    AuditAction: {},
    AuditCategory: {},
  },
};

const load = Module._load;

Module._load = function(request, ...rest) {
  if (Object.prototype.hasOwnProperty.call(stubs, request)) {
    return stubs[request];
  }

  return load.call(this, request, ...rest);
};

const {_internals: backup} = require("./backup");
const {readManifest} = require("./backup_media");

const url = (p, token) =>
  `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/` +
  `${encodeURIComponent(p)}?alt=media&token=${token}`;

const caller = {kind: "superAdmin", uid: "admin", name: "Admin"};
const scope = {scope: "superAdmin", serviceID: ""};

/** Fills the store and bucket. */
function seed() {
  store.clear();
  bucket.objects.clear();
  bucket.put("reports/r1/photo.jpg", crypto.randomBytes(1500), "image/jpeg",
      {firebaseStorageDownloadTokens: "tok-1"});
  bucket.put("responses/r1/scene.png", crypto.randomBytes(900), "image/png",
      {firebaseStorageDownloadTokens: "tok-2"});

  store.set("reports/r1", {
    serviceID: "fire",
    attachments: [url("reports/r1/photo.jpg", "tok-1")],
  });
  store.set("responses/r1_fire", {
    serviceID: "fire",
    reportID: "r1",
    responderAttachments: [
      {url: url("responses/r1/scene.png", "tok-2"), fileName: "scene.png"},
    ],
  });
}

const take = (parts = ["reports"]) =>
  backup.takeBackup({db, caller, scope, parts, label: "manual"});

/** Reads the backup like restoreBackup does. */
const linesOf = (id) => (async function* () {
  const text = bucket.objects.get(`backups/system/${id}.ndjson`).buf.toString();

  for (const line of text.split("\n")) yield line;
})();

test("a backup holds the documents AND the media, plus a manifest",
    async () => {
  seed();

  const meta = await take();
  const file = bucket.objects.get(meta.storagePath);

  assert.ok(file, "the documents file exists");
  assert.equal(meta.formatVersion, 2);
  assert.equal(meta.counts.reports, 1);
  assert.equal(meta.counts.responses, 1);
  assert.equal(meta.media.blobs, 2);
  assert.equal(meta.media.archived, 2);
  assert.ok(meta.mediaBytes > 0);

  // A copy of each file is in the backup area, byte for byte.
  const manifest = await readManifest(linesOf(meta.id));

  assert.equal(manifest.blobs.size, 2);

  for (const blob of manifest.blobs.values()) {
    assert.deepEqual(
        bucket.objects.get(`backups/system/media/${blob.key}`).buf,
        bucket.objects.get(blob.path).buf,
    );
  }

  // Every reference says which record (and field) it belongs to.
  assert.deepEqual(
      manifest.refs.map((r) => [r.c, r.id, r.f]).sort(),
      [
        ["reports", "r1", "attachments.0"],
        ["responses", "r1_fire", "responderAttachments.0.url"],
      ],
  );

  // The documents themselves are untouched: still the original links.
  const lines = file.buf.toString().trim().split("\n").map(JSON.parse);
  const report = lines.find((l) => l.c === "reports");

  assert.equal(report.d.attachments[0], url("reports/r1/photo.jpg", "tok-1"));

  // The list of keys used for cleanup was written.
  const keys = JSON.parse(bucket.objects.get(meta.mediaKeysPath).buf);

  assert.equal(keys.keys.length, 2);
});

test("the file verifies, and a damaged media manifest is refused", async () => {
  seed();

  const meta = await take();
  const file = bucket.file(meta.storagePath);
  const verified = await backup.verifyFile(file, {id: meta.id});

  assert.equal(verified.hasMedia, true);

  // Drop one manifest line: the footer's count no longer matches.
  const record = bucket.objects.get(meta.storagePath);
  const kept = record.buf.toString().split("\n");
  const at = kept.findIndex((l) => l.includes("\"_\":\"ref\""));

  kept.splice(at, 1);
  record.buf = Buffer.from(kept.join("\n"));

  await assert.rejects(
      backup.verifyFile(file, {id: meta.id}),
      /incomplete or damaged/,
  );
});

test("an audit-only backup has no media and still verifies", async () => {
  seed();
  store.set("audit_logs/a1", {action: "x"});

  const meta = await take(["audits"]);

  assert.equal(meta.media, undefined);
  assert.equal(meta.mediaKeysPath, undefined);

  const verified = await backup.verifyFile(
      bucket.file(meta.storagePath), {id: meta.id});

  assert.equal(verified.hasMedia, false);
});

test("a format 1 backup (made before media) still verifies", async () => {
  seed();

  const meta = await take();
  const record = bucket.objects.get(meta.storagePath);
  const lines = record.buf.toString().split("\n").filter((l) => l !== "");
  const old = lines
      .filter((l) => !/"_":"(blob|ref)"/.test(l))
      .map((l) => {
        const row = JSON.parse(l);

        if (row._ === "header") row.format = 1;
        if (row._ === "footer") delete row.media;

        return JSON.stringify(row);
      });

  record.buf = Buffer.from(old.join("\n") + "\n");

  const verified = await backup.verifyFile(
      bucket.file(meta.storagePath), {id: meta.id});

  assert.equal(verified.hasMedia, false);
});

test("deleting a backup keeps shared media another backup still needs",
    async () => {
      seed();

      const first = await take();
      const second = await take();

      store.set(`backups/${first.id}`, {...first, scope: "superAdmin"});
      store.set(`backups/${second.id}`, {...second, scope: "superAdmin"});

      // Age every shared copy past the safety window.
      for (const [name, obj] of bucket.objects) {
        if (name.includes("/media/")) {
          obj.metadata.timeCreated = obj.metadata.updated =
            new Date(Date.now() - 6 * 3600 * 1000).toISOString();
        }
      }

      await backup.removeBackupFiles(bucket, {...first, id: first.id});
      store.delete(`backups/${first.id}`);

      const outcome = await backup.gcMediaPool(db, scope);

      assert.equal(outcome.deleted, 0, "the second backup still needs them");

      await backup.removeBackupFiles(bucket, {...second, id: second.id});
      store.delete(`backups/${second.id}`);

      const last = await backup.gcMediaPool(db, scope);

      assert.equal(last.deleted, 2, "nothing needs them any more");
    });
