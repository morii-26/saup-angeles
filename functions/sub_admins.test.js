/**
 * Behaviour tests for sub_admins.js against an in-memory Firestore and Auth.
 * Run with: node --test
 *
 * Needs `firebase-functions` installed (npm install in this folder). The
 * Firebase Admin modules and bootstrap.js are replaced by small fakes before
 * the module under test is loaded, so nothing here touches a real project.
 */
const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

const store = new Map(); // "collection/id" -> data
const authCalls = [];
let failNextSet = false;
let nextCode = 2;

/** Puts the fake world back to: one primary Super Admin, nothing else. */
function resetWorld() {
  store.clear();
  authCalls.length = 0;
  sentMails.length = 0;
  mailShouldFail = false;
  failNextSet = false;
  nextCode = 2;
  store.set("superAdmins/primary", {
    role: "superAdmin",
    fullName: "Root Admin",
    email: "root@example.com",
  });
}

/**
 * A fake document reference.
 *
 * @param {string} collection Collection name.
 * @param {string} id Document id.
 * @return {Object} The reference.
 */
function makeRef(collection, id) {
  const path = `${collection}/${id}`;

  return {
    id,
    path,
    async get() {
      return {
        exists: store.has(path),
        id,
        data: () => store.get(path),
      };
    },
    async set(data) {
      if (failNextSet && collection === "superAdmins") {
        failNextSet = false;
        throw new Error("boom");
      }
      store.set(path, data);
    },
    async create(data) {
      store.set(path, data);
    },
    async update(data) {
      store.set(path, {...store.get(path), ...data});
    },
    async delete() {
      store.delete(path);
    },
  };
}

let autoId = 0;

const fakeDb = {
  collection(name) {
    return {
      doc(id) {
        return makeRef(name, id || `auto${++autoId}`);
      },
      where(field, op, value) {
        return {
          limit() {
            return {
              async get() {
                const docs = [...store.entries()]
                    .filter(([p, d]) => p.startsWith(`${name}/`) &&
                      d[field] === value)
                    .map(([p, d]) => ({id: p.split("/")[1], data: () => d}));

                return {empty: docs.length === 0, docs};
              },
            };
          },
        };
      },
    };
  },
  async runTransaction(fn) {
    return fn({
      get: (ref) => ref.get(),
      set: (ref, data) => store.set(ref.path, data),
      update: (ref, data) =>
        store.set(ref.path, {...store.get(ref.path), ...data}),
      delete: (ref) => store.delete(ref.path),
    });
  },
};

const fakeAuth = {
  async createUser(args) {
    authCalls.push(["createUser", args.email]);

    return {uid: `uid-${args.email}`};
  },
  async deleteUser(uid) {
    authCalls.push(["deleteUser", uid]);
  },
  async revokeRefreshTokens(uid) {
    authCalls.push(["revoke", uid]);
  },
  async updateUser(uid, patch) {
    authCalls.push(["updateUser", uid, patch]);
  },
};

const realLoad = Module._load;

Module._load = function(request, parent, isMain) {
  if (request === "firebase-admin/firestore") {
    return {
      getFirestore: () => fakeDb,
      FieldValue: {serverTimestamp: () => "SERVER_TIME"},
    };
  }
  if (request === "firebase-admin/auth") return {getAuth: () => fakeAuth};
  if (request === "./bootstrap") {
    return {
      generateLoginCode: async () =>
        `SADM${String(nextCode++).padStart(4, "0")}`,
      loginEmailFor: (kind, code) =>
        `${code.toLowerCase()}@superadmin.saupangeles.app`,
    };
  }

  return realLoad.call(this, request, parent, isMain);
};

const {createSubAdminFunctions} = require("./sub_admins");

Module._load = realLoad;

const sentMails = [];
let mailShouldFail = false;

const subAdmins = createSubAdminFunctions({
  sendCredentialsEmail: async (details) => {
    if (mailShouldFail) {
      const error = new Error("smtp down");

      error.code = "ECONNECTION";
      throw error;
    }
    sentMails.push(details);
  },
  generateTemporaryPassword: () => "GeneratedPass123",
  secrets: [],
});

const asPrimary = {
  auth: {uid: "primary", token: {firebase: {sign_in_provider: "password"}}},
};

const validInput = () => ({
  fullName: "Ana Cruz",
  email: "ana.cruz@example.com",
  contactNumber: "09171234567",
  temporaryPassword: "Abcdef123456",
  privileges: ["backups", "verify_users"],
});

/**
 * Runs a callable the way Firebase would.
 *
 * @param {Object} fn The callable.
 * @param {Object} request The request.
 * @return {Promise<Object>} What it returned.
 */
async function call(fn, request) {
  return fn.run(request);
}

/**
 * Asserts the promise rejects with an HttpsError of the given code.
 *
 * @param {Promise} promise The call.
 * @param {string} code Expected error code.
 */
async function rejects(promise, code) {
  await assert.rejects(promise, (error) => error.code === code,
      `expected ${code}`);
}

// ---------------------------------------------------------------------------
// createSubAdmin
// ---------------------------------------------------------------------------

test("createSubAdmin stores a sub-role document with ordered privileges",
    async () => {
      resetWorld();

      const out = await call(subAdmins.createSubAdmin,
          {...asPrimary, data: validInput()});

      assert.equal(out.loginCode, "SADM0002");
      assert.deepEqual(out.privileges, ["verify_users", "backups"]);
      assert.equal(out.password, undefined, "the password is never returned");

      const doc = store.get(`superAdmins/${out.uid}`);

      assert.equal(doc.role, "superAdminSub");
      assert.deepEqual(doc.privileges, ["verify_users", "backups"]);
      assert.equal(doc.mustChangePassword, true);
      assert.equal(doc.createdBy, "primary");
      assert.equal(doc.loginEmail, "sadm0002@superadmin.saupangeles.app");
      assert.equal(JSON.stringify(doc).includes("Abcdef123456"), false);

      const audits = [...store.entries()].filter(([p]) =>
        p.startsWith("audit_logs/"));

      assert.equal(audits.length, 1);
      assert.equal(audits[0][1].action, "admin.sub_role_created");
      assert.equal(audits[0][1].category, "user_management");
    });

test("createSubAdmin is refused for a sub-role caller", async () => {
  resetWorld();
  store.set("superAdmins/sub1", {role: "superAdminSub", privileges: []});

  await rejects(
      call(subAdmins.createSubAdmin, {
        auth: {uid: "sub1", token: {}},
        data: validInput(),
      }),
      "permission-denied",
  );
  assert.equal(authCalls.length, 0);
});

test("createSubAdmin is refused when signed out or unknown", async () => {
  resetWorld();

  await rejects(
      call(subAdmins.createSubAdmin, {data: validInput()}),
      "unauthenticated",
  );
  await rejects(
      call(subAdmins.createSubAdmin, {
        auth: {uid: "stranger", token: {}},
        data: validInput(),
      }),
      "permission-denied",
  );
});

test("createSubAdmin refuses no privileges and unknown privileges",
    async () => {
      resetWorld();

      for (const privileges of [[], ["root_access"], undefined]) {
        await rejects(
            call(subAdmins.createSubAdmin, {
              ...asPrimary,
              data: {...validInput(), privileges},
            }),
            "invalid-argument",
        );
      }

      assert.equal(authCalls.length, 0, "no login is created for bad input");
    });

test("createSubAdmin refuses a duplicate contact email", async () => {
  resetWorld();

  await call(subAdmins.createSubAdmin, {...asPrimary, data: validInput()});
  await rejects(
      call(subAdmins.createSubAdmin, {...asPrimary, data: validInput()}),
      "already-exists",
  );
});

test("createSubAdmin removes the login when saving the profile fails",
    async () => {
      resetWorld();
      failNextSet = true;

      await rejects(
          call(subAdmins.createSubAdmin, {...asPrimary, data: validInput()}),
          "internal",
      );

      assert.deepEqual(
          authCalls.map((c) => c[0]),
          ["createUser", "deleteUser"],
      );
    });

// ---------------------------------------------------------------------------
// updateSubAdminPrivileges
// ---------------------------------------------------------------------------

test("updateSubAdminPrivileges replaces the list and audits the change",
    async () => {
      resetWorld();

      const created = await call(subAdmins.createSubAdmin,
          {...asPrimary, data: validInput()});

      const out = await call(subAdmins.updateSubAdminPrivileges, {
        ...asPrimary,
        data: {uid: created.uid, privileges: ["audit_logs"]},
      });

      assert.deepEqual(out.privileges, ["audit_logs"]);
      assert.deepEqual(
          store.get(`superAdmins/${created.uid}`).privileges, ["audit_logs"]);

      const audit = [...store.entries()]
          .map(([, d]) => d)
          .find((d) => d.action === "admin.sub_role_privileges_updated");

      assert.deepEqual(audit.metadata.previousPrivileges,
          ["verify_users", "backups"]);
    });

test("updateSubAdminPrivileges can never edit the primary Super Admin",
    async () => {
      resetWorld();

      await rejects(
          call(subAdmins.updateSubAdminPrivileges, {
            ...asPrimary,
            data: {uid: "primary", privileges: ["backups"]},
          }),
          "not-found",
      );
      assert.equal(store.get("superAdmins/primary").privileges, undefined);
    });

test("updateSubAdminPrivileges is refused for a sub-role caller", async () => {
  resetWorld();
  store.set("superAdmins/sub1", {role: "superAdminSub", privileges: []});
  store.set("superAdmins/sub2", {role: "superAdminSub", privileges: []});

  await rejects(
      call(subAdmins.updateSubAdminPrivileges, {
        auth: {uid: "sub1", token: {}},
        data: {uid: "sub2", privileges: ["backups"]},
      }),
      "permission-denied",
  );
});

// ---------------------------------------------------------------------------
// removeSubAdmin
// ---------------------------------------------------------------------------

test("removeSubAdmin archives the account, signs it out and deletes the login",
    async () => {
      resetWorld();

      const created = await call(subAdmins.createSubAdmin,
          {...asPrimary, data: validInput()});

      store.set(`sessions/${created.uid}_web`, {sessionId: "x"});
      authCalls.length = 0;

      const out = await call(subAdmins.removeSubAdmin,
          {...asPrimary, data: {uid: created.uid}});

      assert.equal(out.authDeleted, true);
      assert.equal(store.has(`superAdmins/${created.uid}`), false);
      assert.equal(store.has(`sessions/${created.uid}_web`), false);
      assert.equal(
          store.get(`superAdminHistory/${created.uid}`).reason,
          "sub_admin_removed");
      assert.deepEqual(authCalls.map((c) => c[0]), ["revoke", "deleteUser"]);
    });

test("removeSubAdmin can never remove the primary Super Admin", async () => {
  resetWorld();

  await rejects(
      call(subAdmins.removeSubAdmin, {...asPrimary, data: {uid: "primary"}}),
      "not-found",
  );
  assert.equal(store.has("superAdmins/primary"), true);
  assert.equal(authCalls.length, 0);
});

test("removeSubAdmin rejects a malformed id", async () => {
  resetWorld();

  for (const uid of [undefined, "", "a/b", 5]) {
    await rejects(
        call(subAdmins.removeSubAdmin, {...asPrimary, data: {uid}}),
        "invalid-argument",
    );
  }
});

// ---------------------------------------------------------------------------
// Sign-in email
// ---------------------------------------------------------------------------

test("createSubAdmin emails the code, password and privilege summary",
    async () => {
      resetWorld();

      const out = await call(subAdmins.createSubAdmin,
          {...asPrimary, data: validInput()});

      assert.equal(out.emailSent, true);
      assert.equal(sentMails.length, 1);

      const mail = sentMails[0];

      assert.equal(mail.kind, "superAdminSub");
      assert.equal(mail.email, "ana.cruz@example.com");
      assert.equal(mail.loginCode, "SADM0002");
      assert.equal(mail.password, "Abcdef123456");
      assert.equal(mail.dispatcherName, "Root Admin");
      assert.deepEqual(mail.privilegeGroups, [
        {label: "User & Identity Verification", items: ["Verify users"]},
        {
          label: "System & Station Administration",
          items: ["Backup & Restore"],
        },
      ]);
    });

test("a mail failure keeps the account and reports emailSent: false",
    async () => {
      resetWorld();
      mailShouldFail = true;

      const out = await call(subAdmins.createSubAdmin,
          {...asPrimary, data: validInput()});

      assert.equal(out.emailSent, false);
      assert.equal(store.has(`superAdmins/${out.uid}`), true);
      assert.equal(out.password, undefined);

      const created = [...store.values()]
          .find((d) => d.action === "admin.sub_role_created");

      assert.equal(created.metadata.emailSent, false);
    });

// ---------------------------------------------------------------------------
// resendSubAdminCredentials
// ---------------------------------------------------------------------------

test("resend sets a NEW password, emails it and keeps it out of the reply",
    async () => {
      resetWorld();

      const created = await call(subAdmins.createSubAdmin,
          {...asPrimary, data: validInput()});

      sentMails.length = 0;
      authCalls.length = 0;
      store.get(`superAdmins/${created.uid}`).credentialsResentAtMs = 0;

      const out = await call(subAdmins.resendSubAdminCredentials,
          {...asPrimary, data: {uid: created.uid}});

      assert.equal(out.emailSent, true);
      assert.equal(out.temporaryPassword, undefined);
      assert.equal(sentMails[0].password, "GeneratedPass123");
      assert.equal(sentMails[0].resent, true);
      assert.deepEqual(authCalls.map((c) => c[0]), ["updateUser"]);
    });

test("resend returns the new password only when it could not be emailed",
    async () => {
      resetWorld();

      const created = await call(subAdmins.createSubAdmin,
          {...asPrimary, data: validInput()});

      mailShouldFail = true;

      const out = await call(subAdmins.resendSubAdminCredentials,
          {...asPrimary, data: {uid: created.uid}});

      assert.equal(out.emailSent, false);
      assert.equal(out.temporaryPassword, "GeneratedPass123");
    });

test("resend is refused after the person has signed in", async () => {
  resetWorld();

  const created = await call(subAdmins.createSubAdmin,
      {...asPrimary, data: validInput()});

  store.get(`superAdmins/${created.uid}`).mustChangePassword = false;
  authCalls.length = 0;

  await rejects(
      call(subAdmins.resendSubAdminCredentials,
          {...asPrimary, data: {uid: created.uid}}),
      "failed-precondition",
  );
  assert.equal(authCalls.length, 0, "a working password is never reset");
});

test("resend is rate limited and cannot target the primary", async () => {
  resetWorld();

  const created = await call(subAdmins.createSubAdmin,
      {...asPrimary, data: validInput()});

  await call(subAdmins.resendSubAdminCredentials,
      {...asPrimary, data: {uid: created.uid}});
  await rejects(
      call(subAdmins.resendSubAdminCredentials,
          {...asPrimary, data: {uid: created.uid}}),
      "resource-exhausted",
  );
  await rejects(
      call(subAdmins.resendSubAdminCredentials,
          {...asPrimary, data: {uid: "primary"}}),
      "not-found",
  );
});

test("resend is refused for a sub-role caller", async () => {
  resetWorld();
  store.set("superAdmins/sub1", {role: "superAdminSub", privileges: []});

  await rejects(
      call(subAdmins.resendSubAdminCredentials, {
        auth: {uid: "sub1", token: {}},
        data: {uid: "sub1"},
      }),
      "permission-denied",
  );
});
