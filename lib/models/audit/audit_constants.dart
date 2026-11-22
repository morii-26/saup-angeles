// String values used in `audit_logs` documents. Plain constants (not enums)
// because the same documents are written by the mobile app and by Cloud
// Functions, and an unknown value must never break reading a log.

abstract final class AuditCategory {
  static const auth = 'auth';
  static const emergency = 'emergency';
  static const report = 'report';
  static const responder = 'responder';
  static const emergencyService = 'emergency_service';
  static const userManagement = 'user_management';
  static const backup = 'backup';
  static const system = 'system';

  // Written by the mobile Cloud Functions (functions/audit.js, prankDispute.js).
  static const moderation = 'moderation';
  static const account = 'account';
  static const consent = 'consent';

  static const all = [
    auth,
    report,
    responder,
    emergencyService,
    userManagement,
    backup,
    emergency,
    system,
    moderation,
    account,
    consent,
  ];

  static String label(String category) => switch (category) {
        auth => 'Authentication',
        report => 'Reports',
        responder => 'Responders',
        emergencyService => 'Emergency services',
        userManagement => 'User management',
        backup => 'Backup & restore',
        emergency => 'Emergency (mobile)',
        system => 'System',
        moderation => 'Moderation',
        account => 'Accounts',
        consent => 'Guardian consent',
        _ => category,
      };

  /// Tooltip text for the category chips on the Audit Logs screen.
  static String describe(String? category) => switch (category) {
        null => 'Show all system audit records, whatever the category',
        AuditCategory.auth =>
          'Filter logs by authentication events such as logins, logouts and '
              'password changes',
        AuditCategory.report =>
          'Filter logs by report activity such as SMS reports being created, '
              'responders or teams assigned, team leader permission changes, '
              'priorities changed and PDFs exported',
        AuditCategory.responder =>
          'Filter logs by responder account events such as a responder '
              'being created or a responder viewing a reporter\'s medical '
              'information',
        AuditCategory.emergencyService =>
          'Filter logs by emergency service (station) changes such as a '
              'station being created or edited',
        AuditCategory.userManagement =>
          'Filter logs by citizen account events such as a user being '
              'verified',
        AuditCategory.backup =>
          'Filter logs by backup activity such as backups being created, '
              'downloaded, restored or deleted',
        AuditCategory.emergency =>
          'Filter logs by emergency actions reported by the mobile app, '
              'such as call or SMS fallback attempts',
        AuditCategory.system =>
          'Filter logs by system-wide settings changes such as the shared '
              'app date and time being changed',
        AuditCategory.moderation =>
          'Filter logs by prank-report moderation such as strikes added or '
              'removed and prank disputes submitted, approved or rejected',
        AuditCategory.account =>
          'Filter logs by account events recorded by the mobile app\'s '
              'server functions',
        AuditCategory.consent =>
          'Filter logs by guardian consent events for minor accounts',
        _ => 'Filter logs by the "$category" category',
      };
}

enum AuditActorType {
  dispatcher('dispatcher'),
  superAdmin('superAdmin'),
  user('user'),
  system('system'),
  // Written by the mobile Cloud Functions (audit.js resolveActor).
  staff('staff'),
  responder('responder');

  const AuditActorType(this.value);
  final String value;
}

abstract final class AuditSource {
  /// Written by the Flutter web app (or the mobile app).
  static const client = 'client';

  /// Written by a Cloud Function trigger.
  static const server = 'server';
}

abstract final class AuditTargetType {
  static const report = 'report';
  // A per-service response; metadata.reportID is the report it belongs to.
  static const response = 'response';
  static const responder = 'responder';
  static const user = 'user';
  static const emergencyService = 'emergency_service';
  static const backup = 'backup';
  static const system = 'system';
}
