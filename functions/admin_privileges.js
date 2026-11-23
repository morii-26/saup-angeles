"use strict";

/**
 * Privilege catalog for Super Admin SUB-ROLE accounts.
 *
 * A sub-role account lives in `superAdmins/{uid}` with
 * `role: "superAdminSub"` and a `privileges` array of the keys below. The
 * primary Super Admin (`role: "superAdmin"`) implicitly holds every
 * privilege and is the only account that can create, change or remove
 * sub-role accounts. Dashboard and Profile are always available to every
 * account, so they are not privileges.
 *
 * MIRROR of lib/models/admin/admin_privilege.dart. The key strings are the
 * contract (the app, these functions and firestore.rules all use them), so
 * never rename one. admin_privileges.test.js fails when the two lists drift.
 */

const {HttpsError} = require("firebase-functions/v2/https");

const SUB_ADMIN_ROLE = "superAdminSub";

/** Groups, in the order the picker shows them. */
const PRIVILEGE_GROUPS = Object.freeze([
  {
    id: "identity",
    label: "User & Identity Verification",
    privileges: ["verify_users", "guardian_consent"],
  },
  {
    id: "moderation",
    label: "Reports & Oversight",
    privileges: ["all_reports", "global_map"],
  },
  {
    id: "system",
    label: "System & Station Administration",
    privileges: [
      "stations_management",
      "dispatcher_accounts",
      "audit_logs",
      "backups",
    ],
  },
]);

/**
 * What each privilege is called, as the picker and the sign-in email show it.
 * MIRROR of the labels in lib/models/admin/admin_privilege.dart
 * (admin_privileges.test.js fails when they drift).
 */
const PRIVILEGE_LABELS = Object.freeze({
  verify_users: "Verify users",
  guardian_consent: "Guardian Consent",
  all_reports: "All Reports",
  global_map: "Global Map",
  stations_management: "Emergency Services",
  dispatcher_accounts: "Dispatcher accounts",
  audit_logs: "Audit Logs",
  backups: "Backup & Restore",
});

/**
 * Keys that used to be privileges and no longer are. Old `superAdmins`
 * documents (and a stale cached web app) may still carry them. They grant
 * nothing, and normalizePrivileges() drops them quietly instead of refusing
 * the whole request, so the next save cleans the document.
 */
const RETIRED_PRIVILEGES = Object.freeze(["prank_appeals"]);

/** Every key, in catalog order. */
const ALL_PRIVILEGES = Object.freeze(
    PRIVILEGE_GROUPS.flatMap((group) => group.privileges),
);

/**
 * Checks a privilege list sent by the app and returns it cleaned: unique,
 * in catalog order. An empty list is refused (such an account could only
 * open Dashboard and Profile), and so is any key that is not in the
 * catalog, so a caller cannot store a privilege that does not exist. A
 * retired key (see RETIRED_PRIVILEGES) is ignored rather than refused.
 *
 * @param {*} input The submitted value.
 * @return {string[]} The cleaned keys.
 */
function normalizePrivileges(input) {
  if (!Array.isArray(input)) {
    throw new HttpsError(
        "invalid-argument",
        "Choose at least one privilege for this account.",
    );
  }

  const wanted = new Set();

  for (const key of input) {
    if (typeof key === "string" && RETIRED_PRIVILEGES.includes(key)) continue;

    if (typeof key !== "string" || !ALL_PRIVILEGES.includes(key)) {
      throw new HttpsError(
          "invalid-argument",
          "One of the selected privileges is not recognised.",
      );
    }

    wanted.add(key);
  }

  if (wanted.size === 0) {
    throw new HttpsError(
        "invalid-argument",
        "Choose at least one privilege for this account.",
    );
  }

  return ALL_PRIVILEGES.filter((key) => wanted.has(key));
}

/**
 * Groups a privilege list for people to read (the sign-in email): only the
 * groups that have something selected, each with its privileges' labels.
 *
 * @param {string[]} keys Privilege keys (already validated).
 * @return {{label: string, items: string[]}[]} Groups in catalog order.
 */
function summarizePrivileges(keys) {
  const wanted = new Set(keys);

  return PRIVILEGE_GROUPS
      .map((group) => ({
        label: group.label,
        items: group.privileges
            .filter((key) => wanted.has(key))
            .map((key) => PRIVILEGE_LABELS[key]),
      }))
      .filter((group) => group.items.length > 0);
}

/**
 * Whether a `superAdmins/{uid}` document may use a privilege. The same test
 * as adminCan() in firestore.rules: the primary Super Admin may do anything;
 * a sub-role account only what its `privileges` list names, and nothing at
 * all until it has replaced its emailed password.
 *
 * @param {?Object} data The document's data (undefined when it is missing).
 * @param {string} key A privilege key from the catalog.
 * @return {boolean} True when allowed.
 */
function adminHasPrivilege(data, key) {
  if (!data) return false;

  if (data.role === "superAdmin") return true;

  return data.role === SUB_ADMIN_ROLE &&
    data.mustChangePassword !== true &&
    Array.isArray(data.privileges) &&
    data.privileges.includes(key);
}

/**
 * Whether a `superAdmins/{uid}` document is a primary or sub-role account
 * (that is, someone who may use the Super Admin dashboard at all).
 *
 * @param {?Object} data The document's data.
 * @return {boolean} True for either kind.
 */
function isAnyAdminDoc(data) {
  return !!data && (data.role === "superAdmin" || data.role === SUB_ADMIN_ROLE);
}

module.exports = {
  PRIVILEGE_LABELS,
  summarizePrivileges,
  adminHasPrivilege,
  isAnyAdminDoc,
  SUB_ADMIN_ROLE,
  PRIVILEGE_GROUPS,
  ALL_PRIVILEGES,
  RETIRED_PRIVILEGES,
  normalizePrivileges,
};
