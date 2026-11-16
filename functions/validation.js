"use strict";

/**
 * Input rules for the account-creation callables. They repeat, on the server,
 * the rules in lib/utils/validators.dart: the form only saves a round trip, a
 * caller who skips the form still has to pass these. Every checker either
 * returns the cleaned value or throws an `invalid-argument` HttpsError whose
 * message is safe to show to the person using the form.
 */

const {HttpsError} = require("firebase-functions/v2/https");

/**
 * Staff and responders sign in with an 8-character login code, not an email.
 * Firebase Auth needs an email, so each account's Auth address is generated
 * from its code (SADM0001 -> sadm0001@superadmin.saupangeles.app). Nothing is
 * ever sent to these addresses: credentials go to the person's real contact
 * email. A real person may never be given a contact email in one of these
 * domains: it would collide with, or impersonate, a generated login.
 */
const LOGIN_DOMAINS = Object.freeze({
  responder: "responders.saupangeles.app",
  dispatcher: "dispatcher.saupangeles.app",
  superAdmin: "superadmin.saupangeles.app",
});

const RESERVED_LOGIN_DOMAINS = Object.values(LOGIN_DOMAINS);

/**
 * Organisational domains dispatchers must use. EMPTY = any valid domain. To
 * lock dispatcher accounts to your organisation, list the domains here AND in
 * Validators.staffAllowedDomains (lib/utils/validators.dart).
 */
const STAFF_EMAIL_DOMAINS = [];

const DOMAIN_TYPOS = {
  "gmial.com": "gmail.com",
  "gmai.com": "gmail.com",
  "gamil.com": "gmail.com",
  "gnail.com": "gmail.com",
  "gmail.con": "gmail.com",
  "gmail.co": "gmail.com",
  "gmail.cm": "gmail.com",
  "gmail.om": "gmail.com",
  "gmail.comm": "gmail.com",
  "gmail.coom": "gmail.com",
  "yaho.com": "yahoo.com",
  "yahooo.com": "yahoo.com",
  "yahoo.con": "yahoo.com",
  "yahoo.co": "yahoo.com",
  "hotmial.com": "hotmail.com",
  "hotmail.con": "hotmail.com",
  "hotmal.com": "hotmail.com",
  "outlok.com": "outlook.com",
  "outlook.con": "outlook.com",
};

const EMAIL_PATTERN = new RegExp(
    "^[A-Za-z0-9_%+-]+(\\.[A-Za-z0-9_%+-]+)*" +
    "@([A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\\.)+[A-Za-z]{2,24}$",
);

const NAME_PATTERN = /^[\p{L}][\p{L}\p{M} .,'-]*$/u;

/**
 * @param {string} message What the person should read.
 * @return {HttpsError} An invalid-argument error.
 */
function invalid(message) {
  return new HttpsError("invalid-argument", message);
}

/**
 * Collapses whitespace runs and trims the ends.
 *
 * @param {*} value Anything; non-strings become "".
 * @return {string} The cleaned single-line text.
 */
function singleLine(value) {
  return typeof value === "string" ? value.replace(/\s+/g, " ").trim() : "";
}

/**
 * A person's name: 2-100 characters, letters, spaces and . , ' - only.
 *
 * @param {*} value The submitted name.
 * @return {string} The cleaned name.
 */
function checkFullName(value) {
  const name = singleLine(value);

  if (name.length === 0) throw invalid("The full name is required.");

  if (name.length < 2 || name.length > 100) {
    throw invalid("The full name must be 2 to 100 characters.");
  }

  if (!NAME_PATTERN.test(name) || (name.match(/\p{L}/gu) || []).length < 2) {
    throw invalid("The full name can only use letters, spaces and . , ' -");
  }

  return name;
}

/**
 * Syntax check of an email address.
 *
 * @param {*} value The submitted address.
 * @return {string} The address, trimmed and lower-cased.
 */
function checkEmail(value) {
  const email = typeof value === "string" ? value.trim().toLowerCase() : "";

  if (email.length === 0) throw invalid("The email address is required.");

  if (
    email.length > 254 ||
    !EMAIL_PATTERN.test(email) ||
    email.split("@")[0].length > 64
  ) {
    throw invalid("The email address is invalid.");
  }

  return email;
}

/**
 * An address a real person receives mail at: valid, not a generated-login
 * address, and not a typo of a popular provider.
 *
 * @param {*} value The submitted address.
 * @return {string} The address, trimmed and lower-cased.
 */
function checkContactEmail(value) {
  const email = checkEmail(value);
  const domain = email.split("@")[1];

  if (
    RESERVED_LOGIN_DOMAINS.some(
        (reserved) => domain === reserved || domain.endsWith("." + reserved),
    )
  ) {
    throw invalid(
        "That email domain is reserved for system logins. " +
        "Use a real email address.",
    );
  }

  if (DOMAIN_TYPOS[domain]) {
    throw invalid(`Did you mean @${DOMAIN_TYPOS[domain]}?`);
  }

  return email;
}

/**
 * A dispatcher's address: a contact email that also follows the
 * organisation's domain rule, when one is configured.
 *
 * @param {*} value The submitted address.
 * @return {string} The address, trimmed and lower-cased.
 */
function checkStaffEmail(value) {
  const email = checkContactEmail(value);

  if (
    STAFF_EMAIL_DOMAINS.length > 0 &&
    !STAFF_EMAIL_DOMAINS.includes(email.split("@")[1])
  ) {
    const domains = STAFF_EMAIL_DOMAINS.join(", @");

    throw invalid(`Use your organisation email (@${domains}).`);
  }

  return email;
}

/**
 * A password being CREATED for someone: 8-128 characters, no spaces, with an
 * uppercase letter, a lowercase letter and a number.
 *
 * @param {*} value The submitted password.
 * @return {string} The password, unchanged.
 */
function checkTemporaryPassword(value) {
  if (typeof value !== "string" || value.length < 8) {
    throw invalid("The password needs at least 8 characters.");
  }

  if (value.length > 128) throw invalid("The password is too long.");

  if (/\s/.test(value)) throw invalid("The password cannot contain spaces.");

  if (!/[A-Z]/.test(value) || !/[a-z]/.test(value) || !/[0-9]/.test(value)) {
    throw invalid(
        "The password needs an uppercase letter, a lowercase letter " +
        "and a number.",
    );
  }

  return value;
}

/**
 * Reduces a Philippine phone number to digits with a leading 0. "+63..." and
 * "63..." become "0...". Returns null for text with anything else in it.
 *
 * @param {*} raw The submitted number.
 * @return {?string} The digits, "" for blank, or null when not a number.
 */
function normalizePhone(raw) {
  const text = typeof raw === "string" ? raw.trim() : "";

  if (text === "") return "";

  if (!/^\+?[0-9()\-\s]+$/.test(text)) return null;

  let digits = text.replace(/[^0-9]/g, "");

  if (text.startsWith("+")) {
    if (!digits.startsWith("63")) return null;

    digits = "0" + digits.slice(2);
  } else if (digits.startsWith("63") && digits.length === 12) {
    digits = "0" + digits.slice(2);
  }

  return digits;
}

/**
 * A person's contact number: an 11-digit mobile number starting 09.
 *
 * @param {*} raw The submitted number.
 * @return {string} The canonical 11 digits.
 */
function checkMobile(raw) {
  const digits = normalizePhone(raw);

  if (digits === "") throw invalid("The contact number is required.");

  if (digits === null || !/^09[0-9]{9}$/.test(digits)) {
    throw invalid(
        "The contact number must be an 11-digit mobile number starting " +
        "with 09, for example 09123456789.",
    );
  }

  return digits;
}

module.exports = {
  LOGIN_DOMAINS,
  RESERVED_LOGIN_DOMAINS,
  singleLine,
  checkFullName,
  checkEmail,
  checkContactEmail,
  checkStaffEmail,
  checkTemporaryPassword,
  normalizePhone,
  checkMobile,
};
