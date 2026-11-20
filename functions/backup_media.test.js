/**
 * Tests for backup_media.js against an in-memory Storage bucket.
 * Run with: node --test
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const crypto = require("crypto");
const fs = require("fs");
const os = require("os");
const path = require("path");
const {spawnSync} = require("child_process");
const Module = require("module");

// The Firebase logger is not needed here (and is noisy): stub it.
const load = Module._load;

Module._load = function(request, ...rest) {
  if (request === "firebase-functions/logger") {
    return {warn() {}, error() {}, info() {}};
  }

  return load.call(this, request, ...rest);
};

const media = require("./backup_media");
const logic = require("./backup_media_logic");

const {fakeBucket, BUCKET} = require("./fake_bucket");
const PREFIXES = logic.allowedPrefixes("");
const HOUR = 60 * 60 * 1000;

const url = (p, token) =>
  `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/` +
  `${encodeURIComponent(p)}?alt=media&token=${token}`;

/** @return {Object} A bucket with a photo, a video and a doc to back up. */
function scenario() {
  const bucket = fakeBucket();

  bucket.put("reports/r1/photo.jpg", crypto.randomBytes(2048), "image/jpeg",
      {firebaseStorageDownloadTokens: "tok-photo"});
  bucket.put("reports/r2/clip.mp4", crypto.randomBytes(4096), "video/mp4",
      {firebaseStorageDownloadTokens: "tok-clip"});
  bucket.put("verification_docs/u1/id.jpg", Buffer.from("SECRET"),
      "image/jpeg");

  const reports = {
    r1: {
      attachments: [url("reports/r1/photo.jpg", "tok-photo")],
      reporterSnapshot: {photoPath: "reports/r1/photo.jpg"},
    },
    // Same photo again, plus a video, a dead link and two links we refuse.
    r2: {
      attachments: [
        url("reports/r1/photo.jpg", "tok-photo"),
        {url: url("reports/r2/clip.mp4", "tok-clip"), fileName: "clip.mp4"},
        url("reports/r2/deleted.jpg", "tok-gone"),
        url("verification_docs/u1/id.jpg", "tok-id"),
        "https://example.com/external.jpg",
      ],
    },
  };

  const refs = [];
  const collector = media.createCollector(PREFIXES);

  for (const [id, data] of Object.entries(reports)) {
    collector.add("reports", id, data);
  }

  refs.push(...collector.refs);

  return {bucket, refs};
}

const archive = (bucket, refs, extra = {}) => media.archiveMedia({
  bucket,
  scopeKey: "system",
  refs,
  prefixes: PREFIXES,
  budgetMs: 60000,
  ...extra,
});

const asLines = (result) => [...result.blobRows, ...result.refRows]
    .map((row) => JSON.stringify(row));

const manifestOf = async (result) =>
  media.readManifest((async function* () {
    yield* asLines(result);
  })());

test("archive: files are copied into the pool, once, with reasons for the rest",
    async () => {
      const {bucket, refs} = scenario();
      const result = await archive(bucket, refs);
      const s = result.summary;

      // r1 photo (used twice) + r2 clip = 2 files; 5 refs resolved to files
      // or not: photo x2, clip, deleted, id doc, external, snapshot path.
      assert.equal(s.blobs, 2);
      assert.equal(s.copied, 2);
      assert.equal(s.archived, 4); // photo x3 (2 attachments + snapshot), clip
      assert.equal(s.missing, 1);
      assert.equal(s.skipped, 2);
      assert.equal(s.incomplete, false);

      const reasons = result.refRows
          .filter((r) => r.status !== "archived")
          .map((r) => r.reason)
          .sort();

      assert.deepEqual(reasons, ["external", "not_allowed", "source_missing"]);

      for (const blob of result.blobRows) {
        const pooled = bucket.objects.get(`backups/system/media/${blob.key}`);

        assert.ok(pooled, "the file is in the pool");
        assert.deepEqual(
            pooled.buf, bucket.objects.get(blob.path).buf, "same bytes");
        assert.equal(pooled.metadata.metadata.firebaseStorageDownloadTokens,
            undefined, "the pool copy carries no public token");
      }

      // The ID document was never read into the backup.
      assert.equal(
          [...bucket.objects.keys()].some((k) => k.includes("id.jpg") &&
          k.startsWith("backups/")), false);
    });

test("archive: a second backup reuses the pool, copying nothing",
    async () => {
      const {bucket, refs} = scenario();
      const first = await archive(bucket, refs);
      const second = await archive(bucket, refs);

      assert.equal(second.summary.copied, 0);
      assert.deepEqual(second.keys.sort(), first.keys.sort());
    });

test("archive: a replaced file becomes a new blob; the old one is kept",
    async () => {
      const {bucket, refs} = scenario();
      const first = await archive(bucket, refs);

      bucket.put("reports/r1/photo.jpg", crypto.randomBytes(100), "image/jpeg");

      const second = await archive(bucket, refs);

      assert.equal(second.summary.copied, 1);
      assert.equal(new Set([...first.keys, ...second.keys]).size, 3);
    });

test("archive: oversize files and an exhausted time budget are recorded",
    async () => {
      const {bucket, refs} = scenario();
      const big = await archive(bucket, refs, {maxBytes: 3000});

      assert.equal(big.summary.blobs, 1);
      assert.ok(big.refRows.some((r) => r.reason === "too_large"));

      let tick = 0;
      const late = await archive(bucket, refs, {
        budgetMs: 10,
        now: () => (tick += 50),
      });

      assert.equal(late.summary.incomplete, true);
      assert.equal(late.summary.blobs, 0);
      assert.ok(late.refRows.some((r) => r.reason === "time_budget"));
    });

const restore = async (bucket, result, extra = {}) => media.restoreMedia({
  bucket,
  scopeKey: "system",
  backupId: "b1",
  manifest: await manifestOf(result),
  collections: ["reports", "responses"],
  prefixes: PREFIXES,
  mode: "missing",
  dryRun: false,
  ...extra,
});

test("restore: a deleted file returns to its path with its token", async () => {
  const {bucket, refs} = scenario();
  const result = await archive(bucket, refs);
  const original = bucket.objects.get("reports/r2/clip.mp4").buf;

  bucket.objects.delete("reports/r2/clip.mp4");

  const stats = await restore(bucket, result);

  assert.equal(stats.missing, 1);
  assert.equal(stats.written, 1);
  assert.equal(stats.unchanged, 1);
  assert.equal(stats.failed, 0);
  assert.equal(stats.skipped, 3); // the three refs the backup could not keep

  const back = bucket.objects.get("reports/r2/clip.mp4");

  assert.deepEqual(back.buf, original);
  assert.equal(back.metadata.metadata.firebaseStorageDownloadTokens,
      "tok-clip", "the URL already stored in the document works again");
  assert.equal(back.metadata.metadata.restoredFromBackup, "b1");
});

test("restore: a dry run changes nothing", async () => {
  const {bucket, refs} = scenario();
  const result = await archive(bucket, refs);

  bucket.objects.delete("reports/r2/clip.mp4");

  const stats = await restore(bucket, result, {dryRun: true});

  assert.equal(stats.missing, 1);
  assert.equal(stats.written, 0);
  assert.equal(bucket.objects.has("reports/r2/clip.mp4"), false);
});

test("restore: a changed file is left alone, or reverted in overwrite mode",
    async () => {
      const {bucket, refs} = scenario();
      const result = await archive(bucket, refs);
      const original = bucket.objects.get("reports/r1/photo.jpg").buf;

      bucket.put("reports/r1/photo.jpg", Buffer.from("newer"), "image/jpeg",
          {firebaseStorageDownloadTokens: "tok-live"});

      const kept = await restore(bucket, result);

      assert.equal(kept.changed, 1);
      assert.equal(kept.written, 0);
      assert.deepEqual(
          bucket.objects.get("reports/r1/photo.jpg").buf, Buffer.from("newer"));

      const reverted = await restore(bucket, result, {mode: "overwrite"});

      assert.equal(reverted.written, 1);
      assert.deepEqual(
          bucket.objects.get("reports/r1/photo.jpg").buf, original);

      const tokens = bucket.objects.get("reports/r1/photo.jpg").metadata
          .metadata.firebaseStorageDownloadTokens.split(",").sort();

      assert.deepEqual(tokens, ["tok-live", "tok-photo"]);
    });

test("restore: a missing pool copy is reported, not hidden", async () => {
  const {bucket, refs} = scenario();
  const result = await archive(bucket, refs);

  bucket.objects.delete("reports/r2/clip.mp4");

  for (const name of [...bucket.objects.keys()]) {
    if (name.startsWith("backups/")) bucket.objects.delete(name);
  }

  const stats = await restore(bucket, result);

  assert.equal(stats.failed, 1);
  assert.equal(stats.written, 0);
});

test("restore: SECURITY a doctored manifest cannot write outside the media " +
  "folders", async () => {
  const {bucket, refs} = scenario();
  const result = await archive(bucket, refs);
  const manifest = await manifestOf(result);

  for (const blob of manifest.blobs.values()) blob.path = "firestore.rules";
  bucket.objects.delete("reports/r1/photo.jpg");

  const stats = await media.restoreMedia({
    bucket,
    scopeKey: "system",
    backupId: "b1",
    manifest,
    collections: ["reports"],
    prefixes: PREFIXES,
    mode: "overwrite",
    dryRun: false,
  });

  assert.equal(stats.written, 0);
  assert.equal(bucket.objects.has("firestore.rules"), false);
});

test("restore: only the restored collections' media counts", async () => {
  const {bucket, refs} = scenario();
  const result = await archive(bucket, refs);

  bucket.objects.delete("reports/r2/clip.mp4");

  const stats = await restore(bucket, result, {collections: ["responses"]});

  assert.equal(stats.total, 0);
  assert.equal(bucket.objects.has("reports/r2/clip.mp4"), false);
});

test("pool cleanup keeps what a backup needs and anything fresh", async () => {
  const bucket = fakeBucket();
  const old = Date.now() - 5 * HOUR;

  bucket.put("backups/system/media/" + "a".repeat(40), Buffer.from("1"), "x",
      {}, old);
  bucket.put("backups/system/media/" + "b".repeat(40), Buffer.from("2"), "x",
      {}, old);
  bucket.put("backups/system/media/" + "c".repeat(40), Buffer.from("3"), "x",
      {}, Date.now());

  const outcome = await media.pruneMediaPool({
    bucket,
    scopeKey: "system",
    keep: new Set(["a".repeat(40)]),
  });

  assert.deepEqual(outcome, {deleted: 1, kept: 2});
  assert.equal(bucket.objects.has("backups/system/media/" + "b".repeat(40)),
      false);
  assert.equal(bucket.objects.has("backups/system/media/" + "c".repeat(40)),
      true);
});

test("bundle: one valid ZIP with the documents, the files and an index",
    async () => {
      const {bucket, refs} = scenario();
      const result = await archive(bucket, refs);
      const manifest = await manifestOf(result);

      bucket.put(
          "backups/system/b1.ndjson",
          Buffer.from("{\"_\":\"header\"}\n"),
          "application/x-ndjson",
      );

      const destination = bucket.file("backups/system/exports/b1.zip");

      await media.buildBundle({
        bucket,
        scopeKey: "system",
        meta: {id: "b1", filename: "saup-angeles-system-x.ndjson"},
        mainFile: bucket.file("backups/system/b1.ndjson"),
        manifest,
        destination,
        token: "zip-token",
      });

      const zip = bucket.objects.get("backups/system/exports/b1.zip");

      assert.equal(zip.metadata.metadata.firebaseStorageDownloadTokens,
          "zip-token");

      const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), "z-")),
          "b.zip");

      fs.writeFileSync(file, zip.buf);

      const tested = spawnSync("unzip", ["-t", file]);

      if (tested.error) return; // no unzip on this machine

      assert.equal(tested.status, 0, tested.stdout.toString());

      const index = JSON.parse(
          spawnSync("unzip", ["-p", file, "media-index.json"]).stdout);

      assert.equal(index.files.length, 2);
      assert.equal(index.notSaved.length, 3);

      const photo = index.files.find((f) => f.originalPath.endsWith(".jpg"));

      assert.equal(photo.usedBy.length, 3);
      assert.deepEqual(
          spawnSync("unzip", ["-p", file, photo.file]).stdout,
          bucket.objects.get("reports/r1/photo.jpg").buf);
    });

test("bundle: refuses when the media is too large for one file", async () => {
  const bucket = fakeBucket();
  const manifest = {
    blobs: new Map([["a".repeat(40), {
      key: "a".repeat(40),
      path: "reports/x/big.mp4",
      size: media.MAX_BUNDLE_BYTES + 1,
    }]]),
    refs: [],
  };

  await assert.rejects(
      media.buildBundle({
        bucket,
        scopeKey: "system",
        meta: {id: "b1"},
        mainFile: null,
        manifest,
        destination: bucket.file("x.zip"),
        token: "t",
      }),
      (err) => err.code === "bundle_too_large",
  );
});
