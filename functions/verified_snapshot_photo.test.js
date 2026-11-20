/**
 * Tests for the profile-picture parts of verified_snapshot.js. Run with:
 * node --test
 *
 * The Firebase packages are not needed for these pure helpers, so they are
 * replaced with empty stand-ins while the module loads.
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

const stubs = {
  "firebase-functions/v2/firestore": {
    onDocumentCreated: () => ({}),
    onDocumentUpdated: () => ({}),
  },
  "firebase-admin/firestore": {
    FieldValue: {serverTimestamp: () => "SERVER_TIME"},
    Timestamp: {
      now: () => ({fake: "now"}),
      fromMillis: (ms) => ({fake: ms}),
    },
    getFirestore: () => ({}),
  },
  "firebase-functions/logger": {
    info: () => {},
    warn: () => {},
    error: () => {},
  },
};

const realLoad = Module._load;
Module._load = function(request, ...rest) {
  return stubs[request] || realLoad.call(this, request, ...rest);
};
const snapshots = require("./verified_snapshot");
Module._load = realLoad;

const user = {
  firstName: "Maria",
  lastName: "Cruz",
  contactNumber: "0917",
  address: "1 Rizal St",
  profileURL: "https://example.com/new.jpg",
};

test("the stored picture value is part of the identity", () => {
  assert.equal(snapshots.identityOf(user).photoSource, user.profileURL);
  assert.equal(snapshots.identityOf({firstName: "A"}).photoSource, "");
});

test("the first picture field with text wins, like the Dart app", () => {
  const identity = snapshots.identityOf({
    firstName: "A",
    profileURL: "  ",
    photoURL: "second",
    avatarUrl: "last",
  });

  assert.equal(identity.photoSource, "second");
});

test("a snapshot is stale when the picture changed", () => {
  const identity = snapshots.identityOf(user);
  const same = {...identity};

  assert.equal(snapshots.snapshotIsStale(same, identity), false);
  assert.equal(
      snapshots.snapshotIsStale({...same, photoSource: "old"}, identity),
      true);
});

test("the report copy carries the frozen picture, not the live one", () => {
  const copy = snapshots.reportCopyOf("snap1", {
    fullName: "Maria Cruz",
    photoCaptured: true,
    photoPath: "profileSnapshots/u1/snap1.jpg",
    photoSource: "https://example.com/old.jpg",
  });

  assert.equal(copy.photoCaptured, true);
  assert.equal(copy.photoPath, "profileSnapshots/u1/snap1.jpg");
});

test("an old snapshot without a capture adds no picture fields", () => {
  const copy = snapshots.reportCopyOf("snap1", {fullName: "Maria Cruz"});

  assert.equal("photoCaptured" in copy, false);
  assert.equal("photoPath" in copy, false);
});

test("a creation copy keeps the picture captured at filing", () => {
  const copy = snapshots.creationCopyOf("r1", user, {
    photoCaptured: true,
    photoPath: "profileSnapshots/u1/creation_r1.jpg",
    photoSource: user.profileURL,
  });

  assert.equal(copy.source, "creation");
  assert.equal(copy.photoPath, "profileSnapshots/u1/creation_r1.jpg");
  assert.equal(snapshots.creationCopyOf("r1", user).photoCaptured, undefined);
});
