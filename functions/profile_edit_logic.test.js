/**
 * Tests for profile_edit_logic.js. Run with: node --test
 */
const test = require("node:test");
const assert = require("node:assert/strict");

const {
  detectProfileEdit,
  millisOf,
  profileEditMessage,
} = require("./profile_edit_logic");

// A minimal stand-in for verified_snapshot.js identityOf.
const identityOf = (u) => ({
  firstName: u.firstName || "",
  middleName: u.middleName || "",
  lastName: u.lastName || "",
  fullName: [u.firstName, u.middleName, u.lastName]
      .filter(Boolean).join(" ") || u.fullName || "",
  contactNumber: u.contactNumber || "",
  email: u.email || "",
  address: typeof u.address === "string" ? u.address : "",
});

const base = {
  firstName: "Maria",
  lastName: "Cruz",
  contactNumber: "09171234567",
  email: "maria@example.com",
  address: "1 Rizal St",
  updatedAt: 1000,
};

test("millisOf reads every format and never throws", () => {
  assert.equal(millisOf(1500), 1500);
  assert.equal(millisOf("1500"), 1500);
  assert.equal(millisOf({toMillis: () => 42}), 42);
  assert.equal(millisOf(new Date(7)), 7);
  assert.equal(millisOf("1970-01-01T00:00:01.000Z"), 1000);
  assert.equal(millisOf(null), null);
  assert.equal(millisOf(undefined), null);
  assert.equal(millisOf(""), null);
  assert.equal(millisOf("nonsense"), null);
  assert.equal(millisOf({}), null);
  assert.equal(millisOf(NaN), null);
});

test("no change is not an edit", () => {
  const r = detectProfileEdit(base, {...base}, identityOf);
  assert.equal(r.edited, false);
  assert.deepEqual(r.changed, []);
});

test("changed identity fields are named", () => {
  const r = detectProfileEdit(
      base, {...base, contactNumber: "09999999999", address: "2 Luna St"},
      identityOf);
  assert.equal(r.edited, true);
  assert.deepEqual(r.changed, ["contact number", "address"]);
});

test("a name part moved between fields still counts as a name edit", () => {
  const before = {...base, middleName: "", lastName: "Dela Cruz"};
  const after = {...before, middleName: "Dela", lastName: "Cruz"};
  const r = detectProfileEdit(before, after, identityOf);
  assert.deepEqual(r.changed, ["name"]);
});

test("updatedAt moving alone is an edit, in any format", () => {
  const r = detectProfileEdit(
      base, {...base, updatedAt: {toMillis: () => 2000}}, identityOf);
  assert.equal(r.edited, true);
  assert.equal(r.updatedAtChanged, true);
  assert.deepEqual(r.changed, []);
});

test("verification-only writes are not edits", () => {
  const r = detectProfileEdit(
      base,
      {...base, verificationStatus: "approved", verifiedBy: "admin1"},
      identityOf);
  assert.equal(r.edited, false);
});

test("an unreadable or removed updatedAt is not an edit", () => {
  const {updatedAt, ...without} = base; // eslint-disable-line no-unused-vars
  assert.equal(detectProfileEdit(base, without, identityOf).edited, false);
  assert.equal(
      detectProfileEdit(base, {...base, updatedAt: "??"}, identityOf).edited,
      false);
});

test("message lists what changed without values", () => {
  assert.equal(profileEditMessage("Maria Cruz", []),
      "Maria Cruz updated their profile.");
  assert.equal(profileEditMessage("Maria Cruz", ["name"]),
      "Maria Cruz updated their profile (name).");
  assert.equal(
      profileEditMessage("Maria Cruz", ["name", "contact number", "address"]),
      "Maria Cruz updated their profile (name, contact number and address).");
});
