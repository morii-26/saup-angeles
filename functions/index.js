const crypto = require("crypto");

const nodemailer = require("nodemailer");

const {setGlobalOptions} = require("firebase-functions");
const {defineSecret, defineString} = require("firebase-functions/params");
const {onCall, HttpsError} = require("firebase-functions/v2/https");

const {initializeApp} = require("firebase-admin/app");
const {getAuth} = require("firebase-admin/auth");
const {
  getFirestore,
  FieldValue,
} = require("firebase-admin/firestore");

// Must run before any function is defined for the limit to apply.
setGlobalOptions({maxInstances: 10});

initializeApp();

const db = getFirestore();

// ----------------------------------------------------------------------------
// SMTP CONFIGURATION
// ----------------------------------------------------------------------------
// Credentials are Firebase secrets (Secret Manager), never committed:
//   firebase functions:secrets:set SMTP_USER
//   firebase functions:secrets:set SMTP_PASS
// Non-secret settings are params. Override them in functions/.env
// (SMTP_HOST=..., SMTP_PORT=..., MAIL_FROM=...) or accept the defaults.
// MAIL_FROM is the plain sending address (defaults to SMTP_USER). The display
// name shown to the responder is the dispatcher's, set per email below.

const SMTP_USER = defineSecret("SMTP_USER");
const SMTP_PASS = defineSecret("SMTP_PASS");
const SMTP_HOST = defineString("SMTP_HOST", {default: "smtp.gmail.com"});
const SMTP_PORT = defineString("SMTP_PORT", {default: "465"});
const MAIL_FROM = defineString("MAIL_FROM", {default: ""});

const ROLE_LABELS = {
  policeOfficer: "Police Officer",
  firefighter: "Firefighter",
  paramedic: "Paramedic",
  emt: "EMT",
  rescuePersonnel: "Rescue Personnel",
};

const DEPARTMENT_LABELS = {
  medical: "Medical & Rescue",
  police: "Police",
  fire: "Fire",
};

const EMAIL_REGEX = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

// Server-side audit triggers (see audit.js / audit_triggers.js).
const auditTriggers = require("./audit_triggers");

// Checks an emergency service can be a dispatcher's agency (see agency.js).
const {resolveAgency} = require("./agency");

// Input rules shared by the account-creation callables (see validation.js).
const {
  checkFullName,
  checkContactEmail,
  checkStaffEmail,
  checkTemporaryPassword,
  checkMobile,
} = require("./validation");

// Giving one login both a dispatcher and a citizen profile (account_links.js).
const accountLinks = require("./account_links");
const {findLinkableCitizen} = accountLinks;

// First-run Super Admin registration and the login-code helpers.
const {
  createBootstrapFunctions,
  generateLoginCode,
  loginEmailFor,
} = require("./bootstrap");

// Recovery-contact handover of the Super Admin account (succession.js).
const {createSecurityFunctions} = require("./security");
const {createSuccessionFunctions} = require("./succession");

exports.auditReportUpdated = auditTriggers.auditReportUpdated;
exports.auditResponderCreated = auditTriggers.auditResponderCreated;
exports.auditUserUpdated = auditTriggers.auditUserUpdated;
exports.auditEmergencyServiceCreated =
  auditTriggers.auditEmergencyServiceCreated;

// Super Admin verification-queue notifications (see
// verification_notifications.js).
const verificationNotifications = require("./verification_notifications");

exports.notifyVerificationArrival =
  verificationNotifications.notifyVerificationArrival;

// Super Admin alert when a citizen edits their profile.
exports.notifyProfileEdited =
  verificationNotifications.notifyProfileEdited;

// Twice-daily digest of accounts that have waited too long (see
// verification_digest.js).
const verificationDigest = require("./verification_digest");

exports.staleVerificationDigest =
  verificationDigest.staleVerificationDigest;

// Verified-profile snapshots: an immutable copy of the reporter's name,
// contact number and address, locked onto their reports so later profile
// edits cannot rewrite incident history (see verified_snapshot.js).
const verifiedSnapshot = require("./verified_snapshot");

exports.onUserVerified = verifiedSnapshot.onUserVerified;
// A new snapshot whenever an approved profile is edited, so reports filed
// afterwards carry the latest details.
exports.onUserProfileEdited = verifiedSnapshot.onUserProfileEdited;

// Daily automatic backup for the Super Admin (system) and every station
// (dispatcher). Runs every few minutes and backs up when today's backup is
// due at the time (and only if the scope has it turned on) they chose with
// setBackupSchedule.
exports.dailyBackup = require("./daily_backup").dailyBackup;
exports.setBackupSchedule = require("./daily_backup").setBackupSchedule;
exports.stampReporterSnapshotOnCreate =
  verifiedSnapshot.stampReporterSnapshotOnCreate;

// Daily per-account alert once an account has been unverified for 3 days
// (see unverified_account_alerts.js).
const unverifiedAccountAlerts = require("./unverified_account_alerts");

exports.unverifiedAccountAlerts =
  unverifiedAccountAlerts.unverifiedAccountAlerts;

// Super Admin removes a dispatcher; refuses to delete an agency's last one
// (see delete_dispatcher.js).
const {deleteDispatcher} = require("./delete_dispatcher");

exports.deleteDispatcher = deleteDispatcher;

const {adminHasPrivilege} = require("./admin_privileges");
const {createSubAdminFunctions} = require("./sub_admins");

// A dispatcher flags / un-flags a report as a prank; strikes and account
// deactivation are enforced server-side (see prank_flag.js).
const {setReportPrankFlag} = require("./prank_flag");

exports.setReportPrankFlag = setReportPrankFlag;

// Backup and restore of reports (Super Admin and dispatcher) and audit logs
// (Super Admin only); see backup.js.
const backup = require("./backup");

exports.createBackup = backup.createBackup;
exports.restoreBackup = backup.restoreBackup;
exports.getBackupDownloadUrl = backup.getBackupDownloadUrl;
exports.deleteBackup = backup.deleteBackup;

// Police buddy system (legacy): partner officers can no longer be created, but
// existing ones are still freed when their incident ends (partner_officer.js).
const partnerOfficer = require("./partner_officer");

exports.releasePartnerOnResponseEnd =
  partnerOfficer.releasePartnerOnResponseEnd;

// Vehicle co-dispatch: frees the crew sent along with a responder when the
// incident ends (see co_dispatch.js).
const coDispatch = require("./co_dispatch");

exports.releaseCoRespondersOnResponseEnd =
  coDispatch.releaseCoRespondersOnResponseEnd;

// Applies the duty schedule (shifts, leave, swaps) to responders.isOnDuty:
// every 5 minutes, and the moment a responder is released from an incident
// (see duty_schedule.js).
const dutySchedule = require("./duty_schedule");

exports.applyDutySchedule = dutySchedule.applyDutySchedule;
exports.applyDutyOnRelease = dutySchedule.applyDutyOnRelease;

// Copies a notes-free status summary of every service's response onto its
// report, so every involved dispatcher can see the other services' progress
// (see service_statuses.js).
exports.syncServiceStatuses =
  require("./service_statuses").syncServiceStatuses;

// Primary-service dispatcher adds another service (and station) to a live
// incident (see forward_report.js).
exports.forwardReport = require("./forward_report").forwardReport;

// Super Admin: discover Angeles City stations through Google Places API (New)
// and import them into emergencyServices (see places_discovery.js). Needs the
// GOOGLE_PLACES_API_KEY secret.
const placesDiscovery = require("./places_discovery");

exports.discoverEmergencyStations = placesDiscovery.discoverEmergencyStations;
exports.importDiscoveredStations = placesDiscovery.importDiscoveredStations;
exports.changeDiscoveredStationId = placesDiscovery.changeDiscoveredStationId;

exports.createResponder = onCall(
    {secrets: [SMTP_USER, SMTP_PASS]},
    async (request) => {
      // ----------------------------------------------------------------------
      // 1. CHECK AUTHENTICATION
      // ----------------------------------------------------------------------

      if (!request.auth) {
        throw new HttpsError(
            "unauthenticated",
            "You must be signed in to create a responder.",
        );
      }

      // ----------------------------------------------------------------------
      // 2. FIND THE AUTHENTICATED DISPATCHER
      // ----------------------------------------------------------------------

      const dispatcherSnapshot = await db
          .collection("dispatcher")
          .doc(request.auth.uid)
          .get();

      if (!dispatcherSnapshot.exists) {
        throw new HttpsError(
            "permission-denied",
            "You are not authorized to create responders.",
        );
      }

      const dispatcher = dispatcherSnapshot.data();

      // ----------------------------------------------------------------------
      // 3. GET THE DISPATCHER'S DEPARTMENT
      // ----------------------------------------------------------------------

      const department = dispatcher.department;

      if (!["medical", "police", "fire"].includes(department)) {
        throw new HttpsError(
            "failed-precondition",
            "Your dispatcher account has an invalid department.",
        );
      }

      // ----------------------------------------------------------------------
      // 3b. THE DISPATCHER'S AGENCY
      // ----------------------------------------------------------------------
      // Responders inherit the agency (emergency service) their dispatcher was
      // assigned to by the Super Admin. It is read here, from the dispatcher
      // document, and never from the request, so a client cannot choose it.
      // Dispatchers created before agencies existed have none: the responder
      // is still created, with empty agency fields.

      const agencyId = typeof dispatcher.assignedAgencyID === "string" ?
        dispatcher.assignedAgencyID.trim() : "";
      const agencyName = typeof dispatcher.assignedAgencyName === "string" ?
        dispatcher.assignedAgencyName.trim() : "";

      // ----------------------------------------------------------------------
      // 4. READ AND VALIDATE RESPONDER INFORMATION
      // ----------------------------------------------------------------------
      // The password is optional. When the dispatcher typed (or generated)
      // one in the form it is used as the first password; otherwise one is
      // generated below. Either way it is emailed to the responder and
      // returned once to the dispatcher.

      const {fullName, email, contactNumber, role} = request.data || {};
      const suppliedPassword = (request.data || {}).temporaryPassword;

      // Team Leader designation: optional, must be a real boolean when sent.
      // Anything other than `true` stores as false.
      const rawTeamLeader = (request.data || {}).isTeamLeader;

      if (
        rawTeamLeader !== undefined &&
        rawTeamLeader !== null &&
        typeof rawTeamLeader !== "boolean"
      ) {
        throw new HttpsError(
            "invalid-argument",
            "Invalid team leader setting.",
        );
      }

      const isTeamLeader = rawTeamLeader === true;

      // Every responder created here is loginable. Non-loginable (profile
      // only) accounts are no longer created: an explicit `canLogin: false`
      // is refused so an outdated client cannot create one. Historical
      // non-loginable profiles already in Firestore are left untouched.
      const rawCanLogin = (request.data || {}).canLogin;

      if (rawCanLogin === false) {
        throw new HttpsError(
            "invalid-argument",
            "Responders must be able to sign in. Non-loginable accounts " +
            "can no longer be created.",
        );
      }

      const hasSuppliedPassword =
        suppliedPassword !== undefined &&
        suppliedPassword !== null &&
        suppliedPassword !== "";

      if (
        typeof fullName !== "string" ||
        typeof email !== "string" ||
        typeof contactNumber !== "string" ||
        typeof role !== "string"
      ) {
        throw new HttpsError(
            "invalid-argument",
            "Invalid responder information.",
        );
      }

      if (role.trim().length === 0) {
        throw new HttpsError(
            "invalid-argument",
            "Responder information cannot be empty.",
        );
      }

      // Contact email only (credentials are sent here); it is not the
      // sign-in (that is generated below from the responder code, in the
      // reserved responders domain, which a contact email may not use).
      // Lower-cased so duplicates are detected reliably. Each checker throws
      // an invalid-argument error that is safe to show on the form.
      const cleanName = checkFullName(fullName);
      const cleanEmail = checkContactEmail(email);
      const cleanContact = checkMobile(contactNumber);

      if (!Object.keys(ROLE_LABELS).includes(role)) {
        throw new HttpsError(
            "invalid-argument",
            "Invalid responder role.",
        );
      }

      // Mirrors Validators.temporaryPassword on the client (8+ characters,
      // no spaces, upper + lower case and a number).
      if (hasSuppliedPassword) {
        checkTemporaryPassword(suppliedPassword);
      }

      // ----------------------------------------------------------------------
      // 4b. ENFORCE ROLE MATCHES DISPATCHER'S DEPARTMENT
      // ----------------------------------------------------------------------
      // Client-side dropdown filtering is UX only — this is the actual
      // authorization boundary. A police dispatcher must not be able to
      // create a paramedic, and so on. Keep this map in sync with
      // allowedResponderRolesFor() on the client.

      const rolesByDepartment = {
        police: ["policeOfficer"],
        fire: ["firefighter"],
        medical: ["paramedic", "emt", "rescuePersonnel"],
      };

      if (!rolesByDepartment[department].includes(role)) {
        throw new HttpsError(
            "permission-denied",
            "Your department is not authorized to create a responder " +
            "with that role.",
        );
      }

      // ----------------------------------------------------------------------
      // 4c. ONE RESPONDER PER CONTACT EMAIL
      // ----------------------------------------------------------------------
      // Auth no longer enforces this (the Auth email is derived from the
      // responder code), so check the responders collection instead.

      const duplicate = await db
          .collection("responders")
          .where("email", "==", cleanEmail)
          .limit(1)
          .get();

      if (!duplicate.empty) {
        throw new HttpsError(
            "already-exists",
            "A responder with this email address already exists.",
        );
      }

      // ----------------------------------------------------------------------
      // 5. ISSUE THE CODE AND PASSWORD
      // ----------------------------------------------------------------------

      let responderCode;
      let loginEmail;
      let temporaryPassword;

      try {
        responderCode = await generateResponderCode(department);
        temporaryPassword = hasSuppliedPassword ?
          suppliedPassword : generateTemporaryPassword();
        loginEmail = responderLoginEmail(responderCode);
      } catch (error) {
        console.error("Responder code failed:", error && error.message);

        if (error instanceof HttpsError) {
          throw error;
        }

        throw new HttpsError(
            "internal",
            "Failed to create responder.",
        );
      }

      // ----------------------------------------------------------------------
      // 6. EMAIL THE CREDENTIALS FIRST
      // ----------------------------------------------------------------------
      // The Auth account is only created once the email has gone out, so a
      // wrong address or SMTP outage leaves nothing half-created. The
      // trade-off: if step 7 then fails, the responder holds an email for an
      // account that does not exist; the error below tells the dispatcher to
      // disregard it and try again (a retry issues a fresh code).

      try {
        await sendCredentialsEmail({
          fullName: cleanName,
          email: cleanEmail,
          password: temporaryPassword,
          contactNumber: cleanContact,
          role: role,
          department: department,
          responderCode: responderCode,
          dispatcherName: dispatcher.fullName,
          dispatcherEmail: dispatcher.email || request.auth.token.email,
        });
      } catch (mailError) {
        // Metadata only — never the message body or password.
        console.error("Credentials email failed:", {
          code: mailError && mailError.code,
          responseCode: mailError && mailError.responseCode,
          message: mailError && mailError.message,
        });

        throw new HttpsError(
            "unavailable",
            "The credentials email could not be sent, so no account was " +
            "created. Check the email address and try again.",
        );
      }

      // ----------------------------------------------------------------------
      // 7. CREATE THE AUTH ACCOUNT AND THE RESPONDER DOCUMENT
      // ----------------------------------------------------------------------
      // Admin SDK: creating the Auth user here never touches the signed-in
      // dispatcher's session, unlike createUserWithEmailAndPassword on the
      // client. The synthetic address is never emailed to, so it is marked
      // verified up front.

      const afterEmail =
        " The credentials email already sent will not work: please " +
        "disregard it and create the responder again.";

      let createdUser = null;

      try {
        createdUser = await getAuth().createUser({
          email: loginEmail,
          password: temporaryPassword,
          displayName: cleanName,
          emailVerified: true,
        });

        await db.collection("responders").doc(createdUser.uid).set({
          id: createdUser.uid,
          responderCode: responderCode,
          // What the Auth account is registered under (never emailed to).
          loginEmail: loginEmail,
          fullName: cleanName,
          // Real contact email: credentials go here. Not the sign-in.
          email: cleanEmail,
          contactNumber: cleanContact,
          role: role,
          isTeamLeader: isTeamLeader,
          department: department,
          // serviceID is the field firestore.rules read to find a station;
          // assignedAgencyID is kept for the existing web code.
          serviceID: agencyId,
          assignedAgencyID: agencyId,
          assignedAgencyName: agencyName,
          isActive: true,
          // Free to be dispatched. The dispatch flow sets this to false while
          // the responder is on an incident, then back to true.
          isAvailable: true,
          // On shift. Separate from isAvailable: only the duty switch (later
          // the schedule) changes it, never dispatch or release.
          isOnDuty: true,
          createdBy: request.auth.uid,
          createdAt: FieldValue.serverTimestamp(),
        });
      } catch (error) {
        // Log the message only — never anything that could hold the password.
        console.error("createResponder failed:", error && error.message);

        // Clean up the Auth account if it was created
        // but the Firestore operation failed afterward.
        if (createdUser) {
          try {
            await getAuth().deleteUser(createdUser.uid);

            console.log(
                `Cleaned up Auth user ${createdUser.uid} after failure.`,
            );
          } catch (cleanupError) {
            console.error("Failed to clean up Auth user:", cleanupError);
          }
        }

        // The Auth email comes from the responder code, so a clash here is
        // a code collision (e.g. a leftover account), not the user's email.
        if (error && error.code === "auth/email-already-exists") {
          throw new HttpsError(
              "aborted",
              "Could not issue a unique responder code." + afterEmail,
          );
        }

        if (error && error.code === "auth/invalid-password") {
          throw new HttpsError(
              "invalid-argument",
              "That password is not strong enough." + afterEmail,
          );
        }

        // Anything unexpected becomes a generic server error.
        // "aborted", not "internal": the form replaces internal errors with a
        // generic message, which would hide the advice in afterEmail.
        throw new HttpsError(
            "aborted",
            "Failed to create the responder account." + afterEmail,
        );
      }

      // The temporary password is returned exactly once, to the signed-in
      // dispatcher, over the callable's TLS channel. It is not stored in
      // Firestore and not logged.
      return {
        success: true,
        uid: createdUser.uid,
        responderCode: responderCode,
        temporaryPassword: temporaryPassword,
        // Account creation only happens after a successful send.
        emailSent: true,
      };
    },
);

/**
 * Dispatcher login-code prefixes by department. The code becomes the Auth
 * address, e.g. MEDI0001 -> medi0001@dispatcher.saupangeles.app. Responder
 * codes use the same prefixes but live in responders.saupangeles.app, so the
 * two never collide.
 */
const DISPATCHER_CODE_PREFIXES = Object.freeze({
  medical: "MEDI",
  police: "POLI",
  fire: "FIRE",
});

exports.createDispatcher = onCall(
    {secrets: [SMTP_USER, SMTP_PASS]},
    async (request) => {
      // ----------------------------------------------------------------------
      // 1. ONLY A SUPER ADMIN MAY CREATE DISPATCHERS
      // ----------------------------------------------------------------------
      // Same test as isSuperAdmin() in firestore.rules: a superAdmins/{uid}
      // document with role == "superAdmin". Those documents can only be made
      // from the Firebase console or the Admin SDK.

      if (!request.auth) {
        throw new HttpsError(
            "unauthenticated",
            "You must be signed in to create a dispatcher.",
        );
      }

      const adminSnapshot = await db
          .collection("superAdmins")
          .doc(request.auth.uid)
          .get();

      if (
        !adminSnapshot.exists ||
        !adminHasPrivilege(adminSnapshot.data(), "dispatcher_accounts")
      ) {
        throw new HttpsError(
            "permission-denied",
            "You are not allowed to create dispatchers.",
        );
      }

      const admin = adminSnapshot.data();

      // ----------------------------------------------------------------------
      // 2. READ AND VALIDATE THE DISPATCHER'S INFORMATION
      // ----------------------------------------------------------------------

      const {
        fullName,
        email,
        temporaryPassword,
        contactNumber,
        department,
        assignedAgencyID,
      } = request.data || {};

      if (
        typeof fullName !== "string" ||
        typeof email !== "string" ||
        typeof temporaryPassword !== "string" ||
        typeof contactNumber !== "string" ||
        typeof department !== "string"
      ) {
        throw new HttpsError(
            "invalid-argument",
            "Invalid dispatcher information.",
        );
      }

      // Each checker throws an invalid-argument error that is safe to show
      // on the form. They mirror lib/utils/validators.dart.
      const cleanName = checkFullName(fullName);
      const cleanEmail = checkStaffEmail(email);
      const cleanContact = checkMobile(contactNumber);

      checkTemporaryPassword(temporaryPassword);

      if (!["medical", "police", "fire"].includes(department)) {
        throw new HttpsError(
            "invalid-argument",
            "Invalid department.",
        );
      }

      // The agency must exist, be active and belong to this department. Done
      // before the Auth user is created so a bad choice leaves nothing behind.
      const agency = await resolveAgency(db, department, assignedAgencyID);

      // ----------------------------------------------------------------------
      // 3. CREATE THE DISPATCHER
      // ----------------------------------------------------------------------
      // Admin SDK: creating the Auth user here never touches the Super Admin's
      // own browser session.

      let createdUser = null;
      let employeeId;
      let loginCode;
      let loginEmail;
      let dispatcherUid;
      let linkedAccount = false;

      try {
        // The contact email is no longer the Auth address, so "already in
        // use" is checked here (Auth would have refused a duplicate before).
        const duplicate = await db
            .collection("dispatcher")
            .where("email", "==", cleanEmail)
            .limit(1)
            .get();

        if (!duplicate.empty) {
          throw new HttpsError(
              "already-exists",
              "A dispatcher with this email already exists.",
          );
        }

        employeeId = await generateEmployeeId(department);

        // Already a citizen with a verified account? Then that SAME login
        // also gets dashboard access: one identity, two profiles (see
        // account_links.js). Otherwise a separate dashboard login is made.
        const existingCitizen = await findLinkableCitizen(cleanEmail);

        if (existingCitizen) {
          linkedAccount = true;
          dispatcherUid = existingCitizen.uid;
          loginCode = "";
          loginEmail = existingCitizen.email;
        } else {
          // MEDI / POLI / FIRE by department, each with its own counter so
          // the numbers run 0001, 0002... per service.
          loginCode = await generateLoginCode(
              DISPATCHER_CODE_PREFIXES[department],
              `dispatcher_codes_${department}`,
          );

          // Dispatchers sign in with their login code. Firebase Auth needs
          // an email, so it gets one derived from the code; the real address
          // is stored on the profile and is where the credentials are sent.
          loginEmail = loginEmailFor("dispatcher", loginCode);

          createdUser = await getAuth().createUser({
            email: loginEmail,
            password: temporaryPassword,
            displayName: cleanName,
          });

          dispatcherUid = createdUser.uid;
        }

        await db.collection("dispatcher").doc(dispatcherUid).set({
          uid: dispatcherUid,
          fullName: cleanName,
          email: cleanEmail,
          loginCode: loginCode,
          loginEmail: loginEmail,
          // True = this uid is ALSO a citizen account. It must never be
          // deleted with the dispatcher profile (see deleteDispatcher).
          linkedAccount: linkedAccount,
          contactNumber: cleanContact,
          role: "Dispatcher",
          employeeId: employeeId,
          department: department,
          // serviceID is the field firestore.rules read to find a station;
          // assignedAgencyID is kept for the existing web code.
          serviceID: agency.id,
          assignedAgencyID: agency.id,
          assignedAgencyName: agency.name,
          photoURL: null,
          createdBy: request.auth.uid,
          createdAt: FieldValue.serverTimestamp(),
        });
      } catch (error) {
        // Message only - never anything that could hold the password.
        console.error("createDispatcher failed:", error && error.message);

        // Don't leave an Auth account without a dispatcher document. Only an
        // account created HERE: a linked citizen account is never deleted.
        if (createdUser) {
          try {
            await getAuth().deleteUser(createdUser.uid);
          } catch (cleanupError) {
            console.error("Failed to clean up Auth user:", cleanupError);
          }
        }

        if (error instanceof HttpsError) {
          throw error;
        }

        if (error && error.code === "auth/email-already-exists") {
          throw new HttpsError(
              "already-exists",
              "An account with this email already exists.",
          );
        }

        if (error && error.code === "auth/invalid-email") {
          throw new HttpsError(
              "invalid-argument",
              "The email address is invalid.",
          );
        }

        if (error && error.code === "auth/invalid-password") {
          throw new HttpsError(
              "invalid-argument",
              "The temporary password is not strong enough.",
          );
        }

        throw new HttpsError("internal", "Failed to create dispatcher.");
      }

      // ----------------------------------------------------------------------
      // 4. EMAIL THE CREDENTIALS
      // ----------------------------------------------------------------------
      // The account already exists. A mail problem must not undo it: the app
      // reports `emailSent: false` so the Super Admin hands the details over.

      let emailSent = false;

      try {
        await sendCredentialsEmail({
          kind: "dispatcher",
          senderTitle: "Saup Angeles Super Admin",
          fullName: cleanName,
          email: cleanEmail,
          password: temporaryPassword,
          contactNumber: cleanContact,
          department: department,
          employeeId: employeeId,
          loginCode: loginCode,
          linked: linkedAccount,
          agencyName: agency.name,
          dispatcherName: admin.fullName,
          dispatcherEmail: admin.email || request.auth.token.email,
        });

        emailSent = true;
      } catch (mailError) {
        console.error("Dispatcher credentials email failed:", {
          code: mailError && mailError.code,
          responseCode: mailError && mailError.responseCode,
          message: mailError && mailError.message,
        });
      }

      // The password is NOT returned: the Super Admin chose it, and it is
      // not stored or logged.
      return {
        success: true,
        uid: dispatcherUid,
        employeeId: employeeId,
        loginCode: loginCode,
        // The Firebase Auth address behind the code (never emailed to).
        loginEmail: loginEmail,
        linkedExistingAccount: linkedAccount,
        emailSent: emailSent,
      };
    },
);

/**
 * First-run setup: lets the sign-in page ask "does any Super Admin exist?"
 * and register the first one. Both work without being signed in; see
 * bootstrap.js for why and for how a second registration is prevented.
 */
const bootstrapFunctions = createBootstrapFunctions({
  sendCredentialsEmail: sendCredentialsEmail,
  generateTemporaryPassword: generateTemporaryPassword,
  secrets: [SMTP_USER, SMTP_PASS],
});

/**
 * Super Admin sub-role accounts with a chosen set of privileges. Only the
 * primary Super Admin can create, change, remove or re-send them; the sign-in
 * code and password go out through sendCredentialsEmail (kind
 * "superAdminSub"). See sub_admins.js and admin_privileges.js.
 */
const subAdminFunctions = createSubAdminFunctions({
  sendCredentialsEmail: sendCredentialsEmail,
  generateTemporaryPassword: generateTemporaryPassword,
  secrets: [SMTP_USER, SMTP_PASS],
});

exports.createSubAdmin = subAdminFunctions.createSubAdmin;
exports.updateSubAdminPrivileges = subAdminFunctions.updateSubAdminPrivileges;
exports.removeSubAdmin = subAdminFunctions.removeSubAdmin;
exports.resendSubAdminCredentials = subAdminFunctions.resendSubAdminCredentials;

/**
 * Handing the Super Admin account to a new person (succession), started by
 * the recovery contact. See succession.js.
 */
const securityFunctions = createSecurityFunctions({
  sendNoticeEmail: sendNoticeEmail,
  sendCredentialsEmail: sendCredentialsEmail,
  secrets: [SMTP_USER, SMTP_PASS],
});

exports.notifySuperAdminSignIn = securityFunctions.notifySuperAdminSignIn;
exports.changeSuperAdminPassword = securityFunctions.changeSuperAdminPassword;
exports.changeDispatcherPassword = securityFunctions.changeDispatcherPassword;
exports.changeSuperAdminRecoveryContact =
  securityFunctions.changeSuperAdminRecoveryContact;

const successionFunctions = createSuccessionFunctions({
  sendCredentialsEmail: sendCredentialsEmail,
  sendNoticeEmail: sendNoticeEmail,
  generateTemporaryPassword: generateTemporaryPassword,
  secrets: [SMTP_USER, SMTP_PASS],
});

exports.requestSuperAdminSuccession =
  successionFunctions.requestSuperAdminSuccession;
exports.completeSuperAdminSuccession =
  successionFunctions.completeSuperAdminSuccession;
exports.cancelSuperAdminSuccession =
  successionFunctions.cancelSuperAdminSuccession;
exports.runScheduledSuccessions = successionFunctions.runScheduledSuccessions;

exports.ensureCitizenProfile = accountLinks.ensureCitizenProfile;
// Brute-force protection for web sign-in (login_guard.js).
const loginGuard = require("./login_guard");
exports.checkLoginAllowed = loginGuard.checkLoginAllowed;
exports.reportFailedLogin = loginGuard.reportFailedLogin;
exports.clearLoginAttempts = loginGuard.clearLoginAttempts;
exports.getBootstrapStatus = bootstrapFunctions.getBootstrapStatus;
exports.registerFirstSuperAdmin = bootstrapFunctions.registerFirstSuperAdmin;

/**
 * Generates a random temporary password using a CSPRNG.
 *
 * Contains at least one uppercase letter, lowercase letter and digit.
 * Look-alike characters (0/O, 1/l/I) are excluded so it can be read out or
 * typed on a phone without mistakes.
 *
 * @param {number} length Total password length (minimum 8).
 * @return {string} The generated password.
 */
function generateTemporaryPassword(length = 12) {
  const groups = [
    "ABCDEFGHJKLMNPQRSTUVWXYZ",
    "abcdefghijkmnopqrstuvwxyz",
    "23456789",
  ];
  const all = groups.join("");
  const size = Math.max(length, 8);

  const chars = groups.map((group) => group[crypto.randomInt(group.length)]);

  while (chars.length < size) {
    chars.push(all[crypto.randomInt(all.length)]);
  }

  // Fisher-Yates shuffle so the guaranteed characters aren't always first.
  for (let i = chars.length - 1; i > 0; i--) {
    const j = crypto.randomInt(i + 1);
    [chars[i], chars[j]] = [chars[j], chars[i]];
  }

  return chars.join("");
}

/**
 * Collapses whitespace/newlines so a name can't break an email header.
 *
 * @param {*} value Untrusted text.
 * @return {string} Single-line text ('' if not a string).
 */
function singleLine(value) {
  return typeof value === "string" ? value.replace(/\s+/g, " ").trim() : "";
}

/**
 * Escapes text for safe interpolation into HTML.
 *
 * @param {string} value Untrusted text.
 * @return {string} HTML-escaped text.
 */
function escapeHtml(value) {
  return String(value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
}

/**
 * Builds the subject, plain-text and HTML bodies of the onboarding email.
 *
 * @param {Object} details The onboarding payload.
 * @return {{subject: string, text: string, html: string}} Email content.
 */
function buildCredentialsEmail(details) {
  const roleLabel = ROLE_LABELS[details.role] || details.role;
  const departmentLabel =
    DEPARTMENT_LABELS[details.department] || details.department;

  const subject = "Your Saup Angeles responder account";
  const dispatcherName =
    singleLine(details.dispatcherName) || "your dispatcher";

  const text = [
    `Hello ${details.fullName},`,
    "",
    "A Saup Angeles responder account has been created for you.",
    "",
    `Name: ${details.fullName}`,
    `Role: ${roleLabel}`,
    `Department: ${departmentLabel}`,
    `Contact number: ${details.contactNumber}`,
    `Created by: ${dispatcherName}, ${departmentLabel} Department`,
    "",
    "How to sign in",
    `Responder code: ${details.responderCode}`,
    `Temporary password: ${details.password}`,
    "",
    "Sign in to the Saup Angeles responder app with your responder code " +
    "and this password. Your email address is not used to sign in.",
    "",
    "Keep your code and password private and do not share them with anyone.",
    "",
    "If you were not expecting this account, ignore this email and " +
    `contact ${dispatcherName}. You can reply to this email to reach them.`,
  ].join("\n");

  const row = (label, value) =>
    `<tr>
      <td style="padding:6px 16px 6px 0;color:#666;">${label}</td>
      <td style="padding:6px 0;color:#111;">${escapeHtml(value)}</td>
    </tr>`;

  const html = `<!DOCTYPE html>
<html>
  <body style="font-family:Arial,Helvetica,sans-serif;font-size:14px;
    color:#111;line-height:1.5;">
    <div style="max-width:520px;margin:0 auto;padding:24px;">
      <h2 style="margin:0 0 16px;color:#E84E1B;">Saup Angeles</h2>
      <p>Hello ${escapeHtml(details.fullName)},</p>
      <p>A Saup Angeles responder account has been created for you.</p>

      <table style="border-collapse:collapse;margin:16px 0;">
        ${row("Name", details.fullName)}
        ${row("Role", roleLabel)}
        ${row("Department", departmentLabel)}
        ${row("Contact number", details.contactNumber)}
        ${row("Created by", `${dispatcherName}, ${departmentLabel} Department`)}
      </table>

      <p style="margin:16px 0 4px;"><strong>How to sign in</strong></p>
      <table style="border-collapse:collapse;background:#f6f6f6;
        border-radius:6px;padding:8px;">
        <tr>
          <td style="padding:6px 16px 6px 12px;color:#666;">
            Responder code</td>
          <td style="padding:6px 12px 6px 0;font-family:Consolas,monospace;
            font-size:18px;font-weight:bold;letter-spacing:2px;color:#111;">
            ${escapeHtml(details.responderCode)}</td>
        </tr>
        <tr>
          <td style="padding:6px 16px 6px 12px;color:#666;">
            Temporary password</td>
          <td style="padding:6px 12px 6px 0;font-family:Consolas,monospace;
            font-size:16px;letter-spacing:1px;color:#111;">
            ${escapeHtml(details.password)}</td>
        </tr>
      </table>

      <p style="margin-top:16px;">
        Sign in to the Saup Angeles responder app with your
        <strong>responder code</strong> and this password. Your email address
        is not used to sign in.
      </p>
      <p>
        <strong>Keep your code and password private</strong> and do not
        share them with anyone.
      </p>
      <p style="color:#666;font-size:12px;">
        If you were not expecting this account, ignore this email and
        contact ${escapeHtml(dispatcherName)}. You can reply to this email
        to reach them.
      </p>
    </div>
  </body>
</html>`;

  return {subject, text, html};
}

/**
 * Builds the onboarding email for a new dispatcher.
 *
 * @param {Object} details The onboarding payload.
 * @return {{subject: string, text: string, html: string}} Email content.
 */
function buildDispatcherEmail(details) {
  const departmentLabel =
    DEPARTMENT_LABELS[details.department] || details.department;
  const agencyName = singleLine(details.agencyName) || "Not assigned";
  const adminName = singleLine(details.dispatcherName) || "a Super Admin";

  const subject = "Your Saup Angeles dispatcher account";

  const text = [
    `Hello ${details.fullName},`,
    "",
    "A Saup Angeles dispatcher account has been created for you.",
    "",
    `Employee ID: ${details.employeeId}`,
    `Name: ${details.fullName}`,
    `Department: ${departmentLabel}`,
    `Agency: ${agencyName}`,
    `Contact number: ${details.contactNumber}`,
    `Created by: ${adminName}`,
    "",
    ...(details.linked ? [
      "Sign-in details",
      `Email: ${details.email}`,
      "Password: the password of your existing Saup Angeles account",
      "",
      "Your existing account now also has dashboard access. Sign in with " +
      "your usual email and password: no new password was created.",
    ] : [
      "Sign-in details",
      `Login code: ${details.loginCode}`,
      `Temporary password: ${details.password}`,
      "",
      "Type the login code (not your email) in the sign-in box.",
      "Keep this password private and do not share it with anyone.",
    ]),
    "",
    "If you were not expecting this account, ignore this email and " +
    `contact ${adminName}. You can reply to this email to reach them.`,
  ].join("\n");

  const row = (label, value) =>
    `<tr>
      <td style="padding:6px 16px 6px 0;color:#666;">${label}</td>
      <td style="padding:6px 0;color:#111;">${escapeHtml(value)}</td>
    </tr>`;

  // A linked account keeps its own password; otherwise the login code and the
  // temporary password are shown.
  const signInRows = details.linked ?
    row("Email", details.email) +
      row("Password", "your existing account password") :
    row("Login code", details.loginCode) + `<tr>
          <td style="padding:6px 16px 6px 12px;color:#666;">
            Temporary password</td>
          <td style="padding:6px 12px 6px 0;font-family:Consolas,monospace;
            font-size:16px;letter-spacing:1px;color:#111;">
            ${escapeHtml(details.password)}</td>
        </tr>`;

  const signInNote = details.linked ?
    `<p style="margin-top:16px;">Your existing account now also has
        dashboard access. Sign in with your usual email and password: no
        new password was created.</p>` :
    `<p style="margin-top:16px;">
        <strong>Keep this password private</strong> and do not share it
        with anyone.
      </p>`;

  const html = `<!DOCTYPE html>
<html>
  <body style="font-family:Arial,Helvetica,sans-serif;font-size:14px;
    color:#111;line-height:1.5;">
    <div style="max-width:520px;margin:0 auto;padding:24px;">
      <h2 style="margin:0 0 16px;color:#E84E1B;">Saup Angeles</h2>
      <p>Hello ${escapeHtml(details.fullName)},</p>
      <p>A Saup Angeles dispatcher account has been created for you.</p>

      <table style="border-collapse:collapse;margin:16px 0;">
        ${row("Employee ID", details.employeeId)}
        ${row("Name", details.fullName)}
        ${row("Department", departmentLabel)}
        ${row("Agency", agencyName)}
        ${row("Contact number", details.contactNumber)}
        ${row("Created by", adminName)}
      </table>

      <p style="margin:16px 0 4px;"><strong>Sign-in details</strong></p>
      <table style="border-collapse:collapse;background:#f6f6f6;
        border-radius:6px;padding:8px;">
        ${signInRows}
      </table>

      ${signInNote}
      <p style="color:#666;font-size:12px;">
        If you were not expecting this account, ignore this email and
        contact ${escapeHtml(adminName)}. You can reply to this email to
        reach them.
      </p>
    </div>
  </body>
</html>`;

  return {subject, text, html};
}

/**
 * Builds the email that gives the first Super Admin their login code and
 * password.
 *
 * @param {Object} details Name, email, loginCode, password, contactNumber.
 * @return {{subject: string, text: string, html: string}} Email content.
 */
function buildSuperAdminEmail(details) {
  const subject = "Your Saup Angeles Super Admin login";

  const text = [
    `Hello ${details.fullName},`,
    "",
    "You have been registered as the Super Admin of Saup Angeles.",
    "",
    "Sign-in details",
    `Login code: ${details.loginCode}`,
    `Password: ${details.password}`,
    "",
    "Open the Saup Angeles dashboard and type the login code (not your",
    "email) in the sign-in box.",
    "You will be asked to choose your own password the first time you " +
    "sign in. The one above stops working after that.",
    "Keep these details private and do not share them with anyone.",
    ...(details.backupEmailMasked ? [
      "",
      `${details.backupEmailMasked} was named as the recovery contact for` +
      " this account. That person can NOT sign in as you. If you ever" +
      " leave, they can only hand the account over to a new Super Admin," +
      " which removes your access. If that is not the person you chose," +
      " contact your system administrator right away.",
    ] : []),
    "",
    "If you did not register this account, contact your system " +
    "administrator right away.",
  ].join("\n");

  const row = (label, value) =>
    `<tr>
      <td style="padding:6px 16px 6px 12px;color:#666;">${label}</td>
      <td style="padding:6px 12px 6px 0;color:#111;font-family:monospace;
        font-size:15px;">${escapeHtml(value)}</td>
    </tr>`;

  const html = `<!DOCTYPE html>
<html>
  <body style="font-family:Arial,Helvetica,sans-serif;font-size:14px;
    color:#111;line-height:1.5;">
    <div style="max-width:520px;margin:0 auto;padding:24px;">
      <h2 style="margin:0 0 16px;color:#E84E1B;">Saup Angeles</h2>
      <p>Hello ${escapeHtml(details.fullName)},</p>
      <p>You have been registered as the <strong>Super Admin</strong> of
        Saup Angeles.</p>

      <p style="margin:16px 0 4px;"><strong>Sign-in details</strong></p>
      <table style="border-collapse:collapse;background:#f6f6f6;
        border-radius:6px;padding:8px;">
        ${row("Login code", details.loginCode)}
        ${row("Password", details.password)}
      </table>

      <p>Open the Saup Angeles dashboard and type the login code
        (not your email) in the sign-in box.</p>
      <p>You will be asked to choose your own password the first time you
        sign in. The one above stops working after that.</p>
      <p style="color:#666;font-size:13px;">Keep these details private and do
        not share them with anyone.</p>
      ${details.backupEmailMasked ? `<p style="color:#666;font-size:13px;">
        <strong>${escapeHtml(details.backupEmailMasked)}</strong>
        was named as the recovery contact for this account. That person can
        <strong>not</strong> sign in as you. If you ever leave, they can only
        hand the account over to a new Super Admin, which removes your
        access. If that is not the person you chose, contact your system
        administrator right away.</p>` : ""}
      <p style="color:#666;font-size:13px;">If you did not register this
        account, contact your system administrator right away.</p>
    </div>
  </body>
</html>`;

  return {subject, text, html};
}

/**
 * Builds the sign-in email of a Super Admin SUB-ROLE account: who created it,
 * what it may use (a summary of its privileges), and the login code and first
 * password.
 *
 * @param {Object} details fullName, loginCode, password, privilegeGroups
 *     ([{label, items}]), dispatcherName (who created it), resent.
 * @return {{subject: string, text: string, html: string}} Email content.
 */
function buildSubAdminEmail(details) {
  const creator = singleLine(details.dispatcherName) || "the Super Admin";
  const groups = Array.isArray(details.privilegeGroups) ?
    details.privilegeGroups : [];

  const subject = details.resent ?
    "Your new Saup Angeles sign-in details" :
    "Your Saup Angeles Super Admin team account";

  const intro = details.resent ?
    `${creator} sent you new sign-in details. The earlier password no ` +
    "longer works." :
    `${creator} created a Saup Angeles account for you, as part of the ` +
    "Super Admin team.";

  const text = [
    `Hello ${details.fullName},`,
    "",
    intro,
    "",
    "Your role: Super Admin team member (sub-role)",
    "What you can use:",
    "  - Dashboard and Profile (always available)",
    ...groups.map((g) => `  - ${g.label}: ${g.items.join(", ")}`),
    "",
    "Sign-in details",
    `Login code: ${details.loginCode}`,
    `Password: ${details.password}`,
    "",
    "Open the Saup Angeles dashboard and type the login code (not your " +
    "email) in the sign-in box.",
    "You will be asked to choose your own password the first time you " +
    "sign in. The one above stops working after that.",
    "Keep these details private and do not share them with anyone.",
    "",
    "If you were not expecting this account, ignore this email and contact " +
    `${creator}. You can reply to this email to reach them.`,
  ].join("\n");

  const row = (label, value) =>
    `<tr>
      <td style="padding:6px 16px 6px 12px;color:#666;">${label}</td>
      <td style="padding:6px 12px 6px 0;color:#111;font-family:monospace;
        font-size:15px;">${escapeHtml(value)}</td>
    </tr>`;

  const privilegeRows = groups.map((g) =>
    `<li><strong>${escapeHtml(g.label)}:</strong> ` +
    `${escapeHtml(g.items.join(", "))}</li>`).join("\n        ");

  const html = `<!DOCTYPE html>
<html>
  <body style="font-family:Arial,Helvetica,sans-serif;font-size:14px;
    color:#111;line-height:1.5;">
    <div style="max-width:520px;margin:0 auto;padding:24px;">
      <h2 style="margin:0 0 16px;color:#E84E1B;">Saup Angeles</h2>
      <p>Hello ${escapeHtml(details.fullName)},</p>
      <p>${escapeHtml(intro)}</p>

      <p style="margin:16px 0 4px;"><strong>Your role:</strong> Super Admin
        team member (sub-role)</p>
      <p style="margin:8px 0 4px;"><strong>What you can use</strong></p>
      <ul style="margin:0 0 8px;padding-left:20px;">
        <li>Dashboard and Profile (always available)</li>
        ${privilegeRows}
      </ul>

      <p style="margin:16px 0 4px;"><strong>Sign-in details</strong></p>
      <table style="border-collapse:collapse;background:#f6f6f6;
        border-radius:6px;padding:8px;">
        ${row("Login code", details.loginCode)}
        ${row("Password", details.password)}
      </table>

      <p>Open the Saup Angeles dashboard and type the login code
        (not your email) in the sign-in box.</p>
      <p>You will be asked to choose your own password the first time you
        sign in. The one above stops working after that.</p>
      <p style="color:#666;font-size:13px;">Keep these details private and do
        not share them with anyone.</p>
      <p style="color:#666;font-size:12px;">If you were not expecting this
        account, ignore this email and contact ${escapeHtml(creator)}. You can
        reply to this email to reach them.</p>
    </div>
  </body>
</html>`;

  return {subject, text, html};
}

/**
 * Builds the email that tells the RECOVERY CONTACT what they were named for.
 * It holds no login code and no password: the recovery contact cannot sign
 * in, they can only hand the account to a new Super Admin.
 *
 * @param {Object} details fullName, ownerEmailMasked.
 * @return {{subject: string, text: string, html: string}} Email content.
 */
function buildSuperAdminBackupEmail(details) {
  const subject = "You are the recovery contact for Saup Angeles";

  const lines = [
    "Hello,",
    "",
    `${details.fullName} (${details.ownerEmailMasked}) is the Super Admin ` +
    "of Saup Angeles and named this address as the RECOVERY CONTACT of the " +
    "account.",
    "",
    "You cannot sign in as the Super Admin, and you have not been sent a " +
    "password. Your only role: if the Super Admin resigns or becomes " +
    "unavailable, open the Saup Angeles sign-in page, choose \"Super Admin " +
    "recovery\", confirm a code sent to this address, and register the new " +
    "Super Admin. That removes the old Super Admin's access.",
    "",
    "Nothing is needed from you until then. If you were not expecting this, " +
    "contact your system administrator.",
  ];

  const html = `<!DOCTYPE html>
<html>
  <body style="font-family:Arial,Helvetica,sans-serif;font-size:14px;
    color:#111;line-height:1.5;">
    <div style="max-width:520px;margin:0 auto;padding:24px;">
      <h2 style="margin:0 0 16px;color:#E84E1B;">Saup Angeles</h2>
      <p>Hello,</p>
      <p><strong>${escapeHtml(details.fullName)}</strong>
        (${escapeHtml(details.ownerEmailMasked)}) is the Super Admin of Saup
        Angeles and named this address as the <strong>recovery
        contact</strong> of the account.</p>
      <p>You <strong>cannot sign in</strong> as the Super Admin and you have
        not been sent a password. If the Super Admin resigns or becomes
        unavailable, open the Saup Angeles sign-in page, choose
        <em>Super Admin recovery</em>, confirm a code sent to this address and
        register the new Super Admin. That removes the old Super Admin's
        access.</p>
      <p style="color:#666;font-size:13px;">Nothing is needed from you until
        then. If you were not expecting this, contact your system
        administrator.</p>
    </div>
  </body>
</html>`;

  return {subject, text: lines.join("\n"), html};
}

/**
 * Sends a short plain notice (a code, a warning, a confirmation). The text
 * lines are escaped, so untrusted names are safe in them.
 *
 * @param {Object} notice
 * @param {string} notice.to Recipient address.
 * @param {string} notice.subject Subject line.
 * @param {Array<string>} notice.lines Paragraphs of text.
 * @return {Promise<void>} Resolves when the SMTP server accepts the message.
 */
async function sendNoticeEmail({to, subject, lines}) {
  const port = Number(SMTP_PORT.value());

  const transporter = nodemailer.createTransport({
    host: SMTP_HOST.value(),
    port: port,
    secure: port === 465,
    auth: {user: SMTP_USER.value(), pass: SMTP_PASS.value()},
  });

  const paragraphs = lines
      .map((line) => `<p>${escapeHtml(line)}</p>`)
      .join("\n      ");

  const html = `<!DOCTYPE html>
<html>
  <body style="font-family:Arial,Helvetica,sans-serif;font-size:14px;
    color:#111;line-height:1.5;">
    <div style="max-width:520px;margin:0 auto;padding:24px;">
      <h2 style="margin:0 0 16px;color:#E84E1B;">Saup Angeles</h2>
      ${paragraphs}
    </div>
  </body>
</html>`;

  await transporter.sendMail({
    from: {
      name: "Saup Angeles",
      address: MAIL_FROM.value() || SMTP_USER.value(),
    },
    to: to,
    subject: subject,
    text: lines.join("\n\n"),
    html: html,
  });
}

/**
 * Sends the onboarding email (account details + temporary password).
 * Runs inside the callable so SMTP credentials stay on the server.
 *
 * @param {Object} details The onboarding payload.
 * @return {Promise<void>} Resolves when the SMTP server accepts the message.
 */
async function sendCredentialsEmail(details) {
  const port = Number(SMTP_PORT.value());

  const transporter = nodemailer.createTransport({
    host: SMTP_HOST.value(),
    port: port,
    // 465 = implicit TLS. Anything else (e.g. 587) upgrades via STARTTLS.
    secure: port === 465,
    auth: {
      user: SMTP_USER.value(),
      pass: SMTP_PASS.value(),
    },
  });

  let content;

  if (details.kind === "superAdmin") {
    content = buildSuperAdminEmail(details);
  } else if (details.kind === "superAdminBackup") {
    content = buildSuperAdminBackupEmail(details);
  } else if (details.kind === "superAdminSub") {
    content = buildSubAdminEmail(details);
  } else if (details.kind === "dispatcher") {
    content = buildDispatcherEmail(details);
  } else {
    content = buildCredentialsEmail(details);
  }

  const {subject, text, html} = content;

  const dispatcherName = singleLine(details.dispatcherName);
  const dispatcherEmail = singleLine(details.dispatcherEmail);

  const senderTitle = details.senderTitle || "Saup Angeles Dispatcher";

  const mail = {
    // The mailbox is always the shared sending account (Gmail rewrites any
    // other address); only the display name changes per dispatcher.
    from: {
      name: dispatcherName ?
        `${dispatcherName} (${senderTitle})` :
        "Saup Angeles",
      address: MAIL_FROM.value() || SMTP_USER.value(),
    },
    to: details.email,
    subject: subject,
    text: text,
    html: html,
  };

  // Replies go straight to the dispatcher who created the account.
  if (EMAIL_REGEX.test(dispatcherEmail)) {
    mail.replyTo = {
      name: dispatcherName || dispatcherEmail,
      address: dispatcherEmail,
    };
  }

  await transporter.sendMail(mail);
}

/**
 * Responders sign in with their responder code, not an email address.
 * Firebase Auth needs an email, so each responder's Auth account uses one
 * derived from the code (MEDI0001 -> medi0001@<domain>). Nothing is ever
 * sent to it: credentials go to the responder's real contact email, which
 * is stored separately in responders/{uid}.email. The mobile sign-in screen
 * must build the same address (lower-cased code + this domain).
 */
const RESPONDER_LOGIN_DOMAIN = "responders.saupangeles.app";

/**
 * @param {string} responderCode e.g. "MEDI0001".
 * @return {string} The Firebase Auth email for that responder.
 */
function responderLoginEmail(responderCode) {
  return `${responderCode.toLowerCase()}@${RESPONDER_LOGIN_DOMAIN}`;
}

/**
 * Responder code format: a 4-letter department prefix plus a 4-digit number,
 * 8 letters/digits in total and no hyphen, e.g. "MEDI0001".
 */
const RESPONDER_CODE_PREFIXES = {
  medical: "MEDI",
  police: "POLI",
  fire: "FIRE",
};
const RESPONDER_CODE_LENGTH = 8;
const RESPONDER_CODE_DIGITS = RESPONDER_CODE_LENGTH - 4;
const RESPONDER_CODE_MAX = 10 ** RESPONDER_CODE_DIGITS - 1; // 9999

/**
 * Generates the next responder code for a department.
 *
 * The number comes from a per-department counter incremented inside a
 * Firestore transaction, so two responders created at the same moment can
 * never get the same code, and different departments differ by prefix.
 * Codes created before this format (e.g. "MED-0001") keep working: they are
 * stored as-is and the counter simply carries on from where it was.
 *
 * @param {string} department The responder department.
 * @return {Promise<string>} An 8-character alphanumeric code, e.g. MEDI0001.
 */
async function generateResponderCode(department) {
  const prefix = RESPONDER_CODE_PREFIXES[department];

  if (!prefix) {
    throw new Error("Invalid department.");
  }

  const counterRef = db.collection("counters").doc(`responders_${department}`);

  let nextNumber;

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(counterRef);

    nextNumber = (snapshot.exists ? snapshot.data().lastNumber || 0 : 0) + 1;

    // A 5th digit would make the code 9 characters. Stop instead of issuing
    // a code that breaks the fixed length.
    if (nextNumber > RESPONDER_CODE_MAX) {
      throw new HttpsError(
          "resource-exhausted",
          `This department has used all ${RESPONDER_CODE_MAX} responder ` +
          "codes. Contact the system administrator.",
      );
    }

    transaction.set(counterRef, {lastNumber: nextNumber});
  });

  const code =
    `${prefix}${String(nextNumber).padStart(RESPONDER_CODE_DIGITS, "0")}`;

  if (!/^[A-Z0-9]{8}$/.test(code)) {
    throw new Error(`Generated an invalid responder code: ${code}`);
  }

  return code;
}

/**
 * Generates the next dispatcher employee ID for a department, e.g.
 * "DSP-MED-0001". Uses its own counter, separate from responder codes.
 *
 * @param {string} department The dispatcher's department.
 * @return {Promise<string>} The generated employee ID.
 */
async function generateEmployeeId(department) {
  const prefixes = {medical: "MED", police: "POL", fire: "FIR"};

  if (!prefixes[department]) {
    throw new Error("Invalid department.");
  }

  const counterRef = db.collection("counters").doc(`dispatchers_${department}`);

  let nextNumber;

  await db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(counterRef);

    nextNumber = (snapshot.exists ? snapshot.data().lastNumber || 0 : 0) + 1;

    transaction.set(counterRef, {lastNumber: nextNumber});
  });

  return `DSP-${prefixes[department]}-${String(nextNumber).padStart(4, "0")}`;
}
