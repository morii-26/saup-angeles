/**
 * Tests for the pure helpers of profile_photo_archive.js.
 * Run with: node --test
 */
const test = require("node:test");
const assert = require("node:assert/strict");

const {
  parsePhotoSource,
  isArchivablePath,
  extensionFor,
  archivePathFor,
  archiveProfilePhoto,
} = require("./profile_photo_archive");

const BUCKET = "demo.appspot.com";

test("a Firebase download URL is read as a Storage object", () => {
  const url = "https://firebasestorage.googleapis.com/v0/b/demo.appspot.com" +
    "/o/profile_pictures%2Fabc123.jpg?alt=media&token=t";

  assert.deepEqual(parsePhotoSource(url, BUCKET), {
    kind: "storage",
    bucket: "demo.appspot.com",
    path: "profile_pictures/abc123.jpg",
    url: "",
  });
});

test("gs:// links and bare paths are Storage objects", () => {
  assert.equal(
      parsePhotoSource("gs://other/profile/abc.png", BUCKET).bucket, "other");
  assert.equal(
      parsePhotoSource("profile_pictures/abc.png", BUCKET).bucket, BUCKET);
  assert.equal(
      parsePhotoSource("/profile_pictures/abc.png", BUCKET).path,
      "profile_pictures/abc.png");
});

test("Google account photos are allowed, other addresses are not", () => {
  const google = "https://lh3.googleusercontent.com/a/photo=s96";
  assert.equal(parsePhotoSource(google, BUCKET).kind, "external");

  assert.equal(parsePhotoSource("https://evil.example/p.jpg", BUCKET), null);
  assert.equal(
      parsePhotoSource("http://169.254.169.254/latest/meta-data", BUCKET),
      null);
  assert.equal(
      parsePhotoSource("http://lh3.googleusercontent.com/x", BUCKET), null);
  assert.equal(parsePhotoSource("", BUCKET), null);
  assert.equal(parsePhotoSource(null, BUCKET), null);
});

test("only the user's own profile pictures may be archived", () => {
  assert.equal(isArchivablePath("profile_pictures/u1.png", "u1"), true);
  assert.equal(isArchivablePath("users/u1/profile/avatar.jpg", "u1"), true);
  assert.equal(isArchivablePath("profile_pictures/u1_v2.jpg", "u1"), true);
  assert.equal(isArchivablePath("users/u1/avatar.jpg", "u1"), true);
  assert.equal(isArchivablePath("users/u1/photo.png", "u1"), true);

  // Someone else's picture, a verification document, the archive itself.
  assert.equal(isArchivablePath("profile_pictures/u2.png", "u1"), false);
  assert.equal(isArchivablePath("users/u1/documents/id.jpg", "u1"), false);
  assert.equal(isArchivablePath("profileSnapshots/u1/x.jpg", "u1"), false);
  assert.equal(isArchivablePath("profile/../users/u1/id.jpg", "u1"), false);
  assert.equal(isArchivablePath("", "u1"), false);
});

test("the extension follows the content type, then the file name", () => {
  assert.equal(extensionFor("image/jpeg", ""), "jpg");
  assert.equal(extensionFor("image/png; charset=x", ""), "png");
  assert.equal(extensionFor("", "a/b/pic.JPEG"), "jpg");
  assert.equal(extensionFor("application/octet-stream", "pic"), "img");
});

test("archive paths are per user and per snapshot, and safe", () => {
  assert.equal(
      archivePathFor("u1", "creation_r1", "jpg"),
      "profileSnapshots/u1/creation_r1.jpg");
  assert.equal(
      archivePathFor("u1", "a/b c", "png"), "profileSnapshots/u1/a_b_c.png");
});

test("a user with no picture is captured with no path", async () => {
  const result = await archiveProfilePhoto({
    uid: "u1",
    snapshotKey: "s1",
    rawPhoto: "",
  });

  assert.deepEqual(result, {
    photoCaptured: true,
    photoPath: null,
    photoSource: "",
  });
});
