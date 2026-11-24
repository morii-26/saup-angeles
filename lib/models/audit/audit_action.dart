import 'audit_constants.dart';

/// Every audited action. The `code` strings are the contract shared with the
/// mobile app and with functions/audit.js; never rename one.
///
/// Where each is written:
///  * client (Flutter web): dispatcherLogin/Logout, superAdminLogin/Logout,
///    sessionRevoked, reportCreateSms, reportCreateWalkIn, reportExportPdf,
///    clockChanged
///  * server (Cloud Function triggers): reportForwarded (forwardReport
///    callable), reportDispatch, reportPriorityUpdated, reportFireTypeUpdated,
///    responseCreated, responseStatusChanged, responseAssignmentChanged,
///    responderCreated, userVerified, emergencyServiceCreated,
///    emergencyServiceIdChanged,
///    reportPrankFlagged, reportPrankUnflagged, userDeactivated,
///    userReactivated, responseDelegationChanged (the team leader flips a
///    sub leader switch), responderMedicalInfoViewed, subAdminCreated,
///    subAdminPrivilegesUpdated, subAdminRemoved, subAdminCredentialsResent
///  * mobile app: the first block
enum AuditAction {
  // --- Existing mobile actions ---
  login('auth.login', AuditCategory.auth, 'Login'),
  logout('auth.logout', AuditCategory.auth, 'Logout'),
  passwordChanged(
    'auth.password_changed',
    AuditCategory.auth,
    'Password changed',
  ),
  passwordChangeFailed(
    'auth.password_change_failed',
    AuditCategory.auth,
    'Password change failed',
  ),
  phoneLinked('auth.phone_linked', AuditCategory.auth, 'Phone linked'),
  reactivationOtpVerified(
    'auth.reactivation_otp_verified',
    AuditCategory.auth,
    'Reactivation OTP verified',
  ),
  reactivationOtpFailed(
    'auth.reactivation_otp_failed',
    AuditCategory.auth,
    'Reactivation OTP failed',
  ),
  emergencyCallInitiated(
    'emergency.call_initiated',
    AuditCategory.emergency,
    'Emergency call initiated',
  ),
  smsFallbackLaunched(
    'emergency.sms_fallback_launched',
    AuditCategory.emergency,
    'SMS fallback launched',
  ),
  reportSubmitFailed(
    'report.submit_failed',
    AuditCategory.report,
    'Report submit failed',
  ),

  // --- Dispatcher and web auth ---
  dispatcherLogin(
    'auth.dispatcher_login',
    AuditCategory.auth,
    'Dispatcher login',
  ),
  dispatcherLogout(
    'auth.dispatcher_logout',
    AuditCategory.auth,
    'Dispatcher logout',
  ),

  // Added beyond the original list so Super Admin sessions are audited too.
  superAdminLogin(
    'auth.super_admin_login',
    AuditCategory.auth,
    'Super Admin login',
  ),
  superAdminLogout(
    'auth.super_admin_logout',
    AuditCategory.auth,
    'Super Admin logout',
  ),

  // Single-session enforcement: written by the browser that was signed out
  // because the same account signed in somewhere else (dispatcher or Super
  // Admin). metadata.reason is 'concurrent_login'.
  sessionRevoked(
    'auth.session_revoked',
    AuditCategory.auth,
    'Session revoked',
  ),

  // Super Admin account security (written by functions/security.js and
  // functions/succession.js).
  recoveryContactChanged(
    'auth.recovery_contact_changed',
    AuditCategory.auth,
    'Recovery contact changed',
  ),
  successionScheduled(
    'auth.succession_scheduled',
    AuditCategory.auth,
    'Super Admin handover scheduled',
  ),
  successionCancelled(
    'auth.succession_cancelled',
    AuditCategory.auth,
    'Super Admin handover cancelled',
  ),
  successionCompleted(
    'auth.succession_completed',
    AuditCategory.auth,
    'Super Admin handover completed',
  ),

  // --- Dispatcher report management ---
  reportCreateWalkIn(
    'report.create_walk_in',
    AuditCategory.report,
    'Walk-in report logged',
  ),

  reportCreateSms(
    'report.create_sms',
    AuditCategory.report,
    'SMS report created',
  ),
  reportForwarded(
    'report.forwarded',
    AuditCategory.report,
    'Report forwarded',
  ),
  reportDispatch('report.dispatch', AuditCategory.report, 'Responder dispatched'),
  reportPriorityUpdated(
    'report.priority_updated',
    AuditCategory.report,
    'Priority updated',
  ),
  reportFireTypeUpdated(
    'report.fire_type_updated',
    AuditCategory.report,
    'Fire type corrected',
  ),
  reportExportPdf('report.export_pdf', AuditCategory.report, 'PDF exported'),
  reportPrankFlagged(
    'report.prank_flagged',
    AuditCategory.report,
    'Report flagged as prank',
  ),
  reportPrankUnflagged(
    'report.prank_unflagged',
    AuditCategory.report,
    'Prank flag removed',
  ),

  // --- Per-service responses (written by Cloud Functions; targetType
  // 'response', metadata.reportID names the report) ---
  responseCreated(
    'response.created',
    AuditCategory.report,
    'Service response created',
  ),
  responseStatusChanged(
    'response.status_changed',
    AuditCategory.report,
    'Response status changed',
  ),
  // Fires on a change of `assignedTo` OR of `teamID` (a team assigned, swapped
  // or taken off). `changes` carries the before/after values.
  responseAssignmentChanged(
    'response.assignment_changed',
    AuditCategory.report,
    'Response assignment changed',
  ),

  // The team leader flipped a switch on the mobile app. `changes` holds the
  // before/after of `subLeaderCanUpdate` / `subLeaderCanViewMedical`; the
  // actor is the leader.
  responseDelegationChanged(
    'response.delegation_changed',
    AuditCategory.report,
    'Sub leader permission changed',
  ),

  // --- Responder management ---
  responderCreated(
    'responder.created',
    AuditCategory.responder,
    'Responder created',
  ),

  // A responder opened a reporter's medical info from an assigned case
  // (written by the getReporterMedicalInfo callable). metadata: reportID,
  // fields, role ('teamLeader' | 'subLeader'), delegatedBy (the leader's uid,
  // for a sub leader) and teamID.
  responderMedicalInfoViewed(
    'responder.medical_info_viewed',
    AuditCategory.responder,
    'Medical info viewed',
  ),

  // --- Super Admin ---
  userVerified('user.verified', AuditCategory.userManagement, 'User verified'),
  emergencyServiceCreated(
    'emergency_service.created',
    AuditCategory.emergencyService,
    'Emergency service created',
  ),

  // A Discover-added station got a new Station ID (changeDiscoveredStationId).
  // metadata: actorName, oldId, newId, name, serviceType.
  emergencyServiceIdChanged(
    'emergency_service.id_changed',
    AuditCategory.emergencyService,
    'Station ID changed',
  ),

  dispatcherDeleted(
  'dispatcher.deleted',
  AuditCategory.userManagement,
  'Dispatcher deleted',
),

  // Super Admin sub-role accounts (written by the createSubAdmin,
  // updateSubAdminPrivileges and removeSubAdmin Cloud Functions). metadata:
  // actorName, fullName, loginCode, privileges (previousPrivileges on an
  // update, authDeleted on a removal).
  subAdminCreated(
    'admin.sub_role_created',
    AuditCategory.userManagement,
    'Sub-role account created',
  ),
  subAdminPrivilegesUpdated(
    'admin.sub_role_privileges_updated',
    AuditCategory.userManagement,
    'Sub-role privileges changed',
  ),
  subAdminRemoved(
    'admin.sub_role_removed',
    AuditCategory.userManagement,
    'Sub-role account removed',
  ),
  subAdminCredentialsResent(
    'admin.sub_role_credentials_resent',
    AuditCategory.userManagement,
    'Sub-role sign-in email resent',
  ),

  // Written by the setReportPrankFlag Cloud Function.
  userDeactivated(
    'user.deactivated',
    AuditCategory.userManagement,
    'User deactivated',
  ),
  userReactivated(
    'user.reactivated',
    AuditCategory.userManagement,
    'User reactivated',
  ),

  // Minor guardian consent: a Super Admin resets a minor's email send limit
  // (written by the web app, like PDF exports).
  userConsentLimitReset(
    'user.consent_limit_reset',
    AuditCategory.userManagement,
    'Consent send limit reset',
  ),

  // LEGACY: a Super Admin lifted a prank lock from the retired Prank Appeals
  // tab. No new entries are written, but KEEP this value: old audit rows still
  // carry `user.prank_lock_lifted` and the Audit Logs view must decode them.
  userPrankLockLifted(
    'user.prank_lock_lifted',
    AuditCategory.userManagement,
    'Prank lock lifted',
  ),

  // Backup & restore (written by the backup Cloud Functions; targetType
  // 'backup').
  backupCreated('backup.created', AuditCategory.backup, 'Backup created'),
  backupRestored('backup.restored', AuditCategory.backup, 'Backup restored'),
  backupDownloaded(
    'backup.downloaded',
    AuditCategory.backup,
    'Backup downloaded',
  ),
  backupDeleted('backup.deleted', AuditCategory.backup, 'Backup deleted'),
  // Automatic daily backup turned on / off or moved to another time.
  // metadata: enabled, hour, minute, previousEnabled, previousHour,
  // previousMinute, scope, serviceID.
  backupScheduleChanged(
    'backup.schedule_changed',
    AuditCategory.backup,
    'Backup schedule changed',
  ),

  // The shared app date and time (system/appClock), changed by a Dispatcher
  // or a Super Admin. metadata: mode, customTime, keepRunning, previousMode.
  clockChanged(
    'system.clock_changed',
    AuditCategory.system,
    'App date & time changed',
  ),

  // --- Written by the mobile Cloud Functions (prankDispute.js / audit.js) ---
  prankDisputeSubmitted(
    'moderation.prank_dispute_submitted',
    AuditCategory.moderation,
    'Prank dispute submitted',
  ),
  prankDisputeApproved(
    'moderation.prank_dispute_approved',
    AuditCategory.moderation,
    'Prank dispute approved',
  ),
  prankDisputeRejected(
    'moderation.prank_dispute_rejected',
    AuditCategory.moderation,
    'Prank dispute rejected',
  ),
  prankStrikeAdded(
    'moderation.prank_strike_added',
    AuditCategory.moderation,
    'Prank strike added',
  ),
  prankStrikeRemoved(
    'moderation.prank_strike_removed',
    AuditCategory.moderation,
    'Prank strike removed',
  );

  const AuditAction(this.code, this.category, this.label);

  final String code;
  final String category;
  final String label;

  /// Null for a code this build doesn't know (e.g. added by a newer mobile
  /// release); callers fall back to showing the raw code.
  static AuditAction? fromCode(String code) {
    for (final action in values) {
      if (action.code == code) return action;
    }
    return null;
  }
}
