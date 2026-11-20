/**
 * Tests for backup_media_logic.js. Run with: node --test
 */
const test = require("node:test");
const assert = require("node:assert/strict");

const {
  allowedPrefixes,
  extractMediaRefs,
  resolveSource,
  blobKey,
  isAllowedPath,
  tokenOf,
  extensionOf,
  sameContent,
} = require("./backup_media_logic");

const BUCKET = "capstone-project-ae71f.firebasestorage.app";
const PREFIXES = allowedPrefixes("");
const url = (path, token = "tok-1") =>
  `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/` +
  `${encodeURIComponent(path)}?alt=media&token=${token}`;

test("report attachments: strings and maps are both found", () => {
  const refs = extractMediaRefs("reports", "r1", {
    attachments: [
      url("reports/r1/a.jpg"),
      {downloadURL: url("reports/r1/b.mp4"), fileName: "b.mp4", type: "video"},
      {nothing: true},
      42,
      "   ",
    ],
  });

  assert.equal(refs.length, 2);
  assert.equal(refs[0].f, "attachments.0");
  assert.equal(refs[1].f, "attachments.1.downloadURL");
  assert.equal(refs[1].name, "b.mp4");
  assert.equal(refs[1].contentType, "video");
});

test("the frozen profile picture of a report is found", () => {
  const refs = extractMediaRefs("reports", "r1", {
    reporterSnapshot: {photoPath: "profileSnapshots/u1/s1.jpg"},
  });

  assert.deepEqual(refs.map((r) => [r.f, r.kind]),
      [["reporterSnapshot.photoPath", "path"]]);
});

test("response attachments are found, other fields are not", () => {
  const refs = extractMediaRefs("responses", "r1_fire", {
    responderAttachments: [{url: url("responses/r1/p.png"), fileName: "p.png"}],
    responderNotes: [{text: url("reports/never/scanned.jpg")}],
  });

  assert.equal(refs.length, 1);
  assert.equal(refs[0].f, "responderAttachments.0.url");
  assert.deepEqual(
      extractMediaRefs("audit_logs", "x", {attachments: ["a"]}), []);
});

test("a Storage URL in the media folders is allowed, with its token", () => {
  const ref = {raw: url("reports/r1/a.jpg", "abc-123"), kind: "url"};
  const got = resolveSource(ref, BUCKET, PREFIXES);

  assert.equal(got.ok, true);
  assert.equal(got.path, "reports/r1/a.jpg");
  assert.equal(got.token, "abc-123");
});

test("the older appspot.com bucket name is the same bucket", () => {
  const raw = "https://firebasestorage.googleapis.com/v0/b/" +
    "capstone-project-ae71f.appspot.com/o/reports%2Fr1%2Fa.jpg?alt=media";

  assert.equal(resolveSource({raw}, BUCKET, PREFIXES).ok, true);
});

test("gs:// links and bare paths work", () => {
  assert.equal(
      resolveSource({raw: `gs://${BUCKET}/reports/r1/a.jpg`}, BUCKET, PREFIXES)
          .path,
      "reports/r1/a.jpg");
  assert.equal(
      resolveSource({raw: "profileSnapshots/u/s.jpg"}, BUCKET, PREFIXES).ok,
      true);
});

test("SECURITY: other buckets, other folders and traversal are refused", () => {
  const cases = {
    otherBucket: url("reports/r1/a.jpg").replace(BUCKET, "someone-else"),
    idDocument: url("verification_docs/u1/id.jpg"),
    ourBackups: url("backups/system/abc.ndjson"),
    traversal: url("reports/../verification_docs/u1/id.jpg"),
    userProfile: url("profile_pictures/u1.png"),
  };

  for (const [name, raw] of Object.entries(cases)) {
    const got = resolveSource({raw}, BUCKET, PREFIXES);

    assert.equal(got.ok, false, name);
    assert.equal(got.reason, "not_allowed", name);
  }
});

test("SECURITY: an arbitrary web address is never fetched", () => {
  for (const raw of [
    "https://evil.example.com/a.jpg",
    "http://169.254.169.254/computeMetadata/v1/",
    "https://lh3.googleusercontent.com/photo.jpg",
  ]) {
    const got = resolveSource({raw}, BUCKET, PREFIXES);

    assert.equal(got.ok, false, raw);
    assert.equal(got.reason, "external", raw);
  }
});

test("allowed prefixes can be configured, but never include backups/", () => {
  assert.deepEqual(allowedPrefixes("incident_media, reports/"),
      ["incident_media/", "reports/"]);
  assert.deepEqual(allowedPrefixes("backups/, ../x, /abs"), PREFIXES);
  assert.equal(
      isAllowedPath("incident_media/a.jpg", ["incident_media/"]), true);
  assert.equal(isAllowedPath("reports/", PREFIXES), false);
});

test("a blob key follows the file's generation, not the link", () => {
  const a = blobKey(BUCKET, "reports/r1/a.jpg", 111);

  assert.match(a, /^[a-f0-9]{40}$/);
  assert.equal(a, blobKey(BUCKET, "reports/r1/a.jpg", 111));
  assert.notEqual(a, blobKey(BUCKET, "reports/r1/a.jpg", 222));
  assert.notEqual(a, blobKey(BUCKET, "reports/r1/b.jpg", 111));
  assert.equal(a,
      blobKey("capstone-project-ae71f.appspot.com", "reports/r1/a.jpg", 111));
});

test("token, extension and content comparison helpers", () => {
  assert.equal(tokenOf(url("reports/a.jpg", "t-9")), "t-9");
  assert.equal(tokenOf("gs://b/reports/a.jpg"), "");
  assert.equal(extensionOf("Photo.JPG", "x/y", ""), "jpg");
  assert.equal(extensionOf("", "reports/r/clip.mp4", ""), "mp4");
  assert.equal(extensionOf("", "reports/r/blob", "image/png"), "png");
  assert.equal(sameContent({md5Hash: "a"}, {md5: "a"}), true);
  assert.equal(sameContent({md5Hash: "a"}, {md5: "b"}), false);
  assert.equal(sameContent({size: "5"}, {size: 5}), true);
});
