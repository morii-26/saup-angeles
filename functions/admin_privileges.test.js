/**
 * Tests for admin_privileges.js. Run with: node --test
 *
 * Needs `firebase-functions` installed (npm install in this folder), because
 * the module throws HttpsError.
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const {
  PRIVILEGE_GROUPS,
  ALL_PRIVILEGES,
  normalizePrivileges,
  adminHasPrivilege,
  isAnyAdminDoc,
  PRIVILEGE_LABELS,
  summarizePrivileges,
  RETIRED_PRIVILEGES,
} = require("./admin_privileges");

test("every privilege key is unique and snake_case", () => {
  assert.equal(new Set(ALL_PRIVILEGES).size, ALL_PRIVILEGES.length);

  for (const key of ALL_PRIVILEGES) {
    assert.match(key, /^[a-z]+(_[a-z]+)*$/);
  }
});

test("every group has at least one privilege", () => {
  for (const group of PRIVILEGE_GROUPS) {
    assert.ok(group.privileges.length > 0, group.id);
  }
});

test("normalizePrivileges dedupes and returns catalog order", () => {
  assert.deepEqual(
      normalizePrivileges(["backups", "verify_users", "backups"]),
      ["verify_users", "backups"],
  );
});

test("a retired key is dropped quietly, never stored", () => {
  assert.ok(RETIRED_PRIVILEGES.includes("prank_appeals"));
  assert.ok(!ALL_PRIVILEGES.includes("prank_appeals"));

  assert.deepEqual(
      normalizePrivileges(["prank_appeals", "backups"]),
      ["backups"],
  );
});

test("a list holding only a retired key is still refused as empty", () => {
  assert.throws(
      () => normalizePrivileges(["prank_appeals"]),
      (error) => error.code === "invalid-argument",
  );
});

test("a legacy prank_appeals key grants nothing in the summary", () => {
  assert.deepEqual(
      summarizePrivileges(["prank_appeals", "backups"]),
      [{
        label: "System & Station Administration",
        items: ["Backup & Restore"],
      }],
  );
});

test("normalizePrivileges refuses empty, unknown and non-array input", () => {
  for (const bad of [[], ["root"], ["verify_users", 7], "verify_users",
    null, undefined, {}]) {
    assert.throws(
        () => normalizePrivileges(bad),
        (error) => error.code === "invalid-argument",
        JSON.stringify(bad),
    );
  }
});

test("the Dart catalog lists exactly the same keys, in the same order", () => {
  const dart = fs.readFileSync(
      path.join(__dirname, "..", "lib", "models", "admin",
          "admin_privilege.dart"),
      "utf8",
  );

  // Every enum value is written  name(  'key_here',  on its own line. The
  // group enum has the same shape, so its ids are dropped.
  const groupIds = PRIVILEGE_GROUPS.map((g) => g.id);
  const keys = [...dart.matchAll(/^\s+[a-zA-Z]+\(\s*'([a-z_]+)',\s*$/gm)]
      .map((m) => m[1])
      .filter((key) => !groupIds.includes(key));

  assert.deepEqual(keys, ALL_PRIVILEGES);
});

test("the primary Super Admin holds every privilege", () => {
  for (const key of ALL_PRIVILEGES) {
    assert.equal(adminHasPrivilege({role: "superAdmin"}, key), true, key);
  }
});

test("a sub-role account holds only what it was granted", () => {
  const sub = {role: "superAdminSub", privileges: ["backups"]};

  assert.equal(adminHasPrivilege(sub, "backups"), true);
  assert.equal(adminHasPrivilege(sub, "verify_users"), false);
});

test("a sub-role account holds nothing until its first password is replaced",
    () => {
      const sub = {
        role: "superAdminSub",
        privileges: ["backups"],
        mustChangePassword: true,
      };

      assert.equal(adminHasPrivilege(sub, "backups"), false);
    });

test("missing, malformed and other-role documents hold nothing", () => {
  for (const doc of [
    undefined,
    null,
    {},
    {role: "admin", privileges: ["backups"]},
    {role: "superAdminSub"},
    {role: "superAdminSub", privileges: "backups"},
  ]) {
    assert.equal(adminHasPrivilege(doc, "backups"), false, JSON.stringify(doc));
  }
});

test("isAnyAdminDoc accepts the two admin roles only", () => {
  assert.equal(isAnyAdminDoc({role: "superAdmin"}), true);
  assert.equal(isAnyAdminDoc({role: "superAdminSub"}), true);
  assert.equal(isAnyAdminDoc({role: "dispatcher"}), false);
  assert.equal(isAnyAdminDoc(undefined), false);
});

test("every privilege has a label, and the Dart labels match", () => {
  const dart = fs.readFileSync(
      path.join(__dirname, "..", "lib", "models", "admin",
          "admin_privilege.dart"),
      "utf8",
  );

  for (const key of ALL_PRIVILEGES) {
    assert.ok(PRIVILEGE_LABELS[key], key);

    // verifyUsers(\n 'verify_users',\n AdminPrivilegeGroup.x,\n 'Label',
    const match = new RegExp(
        `'${key}',\\s+AdminPrivilegeGroup\\.[a-z]+,\\s+'([^']+)'`,
    ).exec(dart);

    assert.ok(match, `${key} not found in the Dart catalog`);
    assert.equal(match[1], PRIVILEGE_LABELS[key], key);
  }
});

test("summarizePrivileges lists only groups with something selected", () => {
  assert.deepEqual(
      summarizePrivileges(["backups", "guardian_consent", "verify_users"]),
      [
        {
          label: "User & Identity Verification",
          items: ["Verify users", "Guardian Consent"],
        },
        {
          label: "System & Station Administration",
          items: ["Backup & Restore"],
        },
      ],
  );
  assert.deepEqual(summarizePrivileges([]), []);
});
