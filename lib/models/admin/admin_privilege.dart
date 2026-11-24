import 'package:flutter/material.dart';

import '/utils/super_admin_tabs.dart';

/// What a Super Admin SUB-ROLE account may do, privilege by privilege, shown
/// in the create / edit dialogs in the groups below.
///
/// The primary Super Admin implicitly holds every privilege. Dashboard and
/// Profile are open to every account and are therefore not privileges.
///
/// MIRROR of functions/admin_privileges.js. The key strings are the contract
/// between the app, the Cloud Functions and firestore.rules: never rename one.
/// functions/admin_privileges.test.js fails if the two lists drift.
enum AdminPrivilegeGroup {
  identity(
    'identity',
    'User & Identity Verification',
    'Citizen accounts and parental consent.',
    Icons.verified_user_outlined,
  ),
  moderation(
    'moderation',
    'Reports & Oversight',
    'Reports and live incidents across every department.',
    Icons.gavel_outlined,
  ),
  system(
    'system',
    'System & Station Administration',
    'Stations, dispatcher accounts, logs and backups.',
    Icons.settings_outlined,
  );

  const AdminPrivilegeGroup(this.id, this.label, this.description, this.icon);

  final String id;
  final String label;
  final String description;
  final IconData icon;

  /// The privileges in this group, in catalog order.
  List<AdminPrivilege> get privileges => AdminPrivilege.values
      .where((privilege) => privilege.group == this)
      .toList(growable: false);
}

enum AdminPrivilege {
  verifyUsers(
    'verify_users',
    AdminPrivilegeGroup.identity,
    'Verify users',
    'Review citizen accounts and their documents, then approve or reject '
        'them.',
    SuperAdminTabs.userVerification,
  ),
  guardianConsent(
    'guardian_consent',
    AdminPrivilegeGroup.identity,
    'Guardian Consent',
    'Monitor parental consent for minor accounts and reset the consent '
        'email limit.',
    SuperAdminTabs.guardianConsent,
  ),
  allReports(
    'all_reports',
    AdminPrivilegeGroup.moderation,
    'All Reports',
    'See reports across Police, Fire, and Medical & Rescue, and export them.',
    SuperAdminTabs.allReports,
  ),
  globalMap(
    'global_map',
    AdminPrivilegeGroup.moderation,
    'Global Map',
    'Watch live incidents from every department on the map.',
    SuperAdminTabs.globalMap,
  ),
  stationsManagement(
    'stations_management',
    AdminPrivilegeGroup.system,
    'Emergency Services',
    'Add and edit stations and their map locations.',
    SuperAdminTabs.emergencyServices,
  ),
  dispatcherAccounts(
    'dispatcher_accounts',
    AdminPrivilegeGroup.system,
    'Dispatcher accounts',
    'Create and delete dispatcher accounts.',
    SuperAdminTabs.dispatchers,
  ),
  auditLogs(
    'audit_logs',
    AdminPrivilegeGroup.system,
    'Audit Logs',
    'Read who did what, from the web and mobile apps.',
    SuperAdminTabs.auditLogs,
  ),
  backups(
    'backups',
    AdminPrivilegeGroup.system,
    'Backup & Restore',
    'Create, download and restore backups, and set the automatic backup. '
        'Backups contain reports and audit logs.',
    SuperAdminTabs.backup,
  );

  const AdminPrivilege(
    this.key,
    this.group,
    this.label,
    this.description,
    this.tab,
  );

  /// The string stored in `superAdmins/{uid}.privileges`.
  final String key;
  final AdminPrivilegeGroup group;
  final String label;
  final String description;

  /// The Super Admin sidebar tab this privilege opens (see [SuperAdminTabs]).
  final int tab;

  /// The privilege stored under [key], or null for a key this version of the
  /// app does not know: a newer deploy may add some, and a retired one such
  /// as the legacy `prank_appeals` key may still sit in old `superAdmins`
  /// documents. Both are skipped, never an error, so no unknown badge is
  /// drawn and the key is dropped the next time the privileges are saved.
  static AdminPrivilege? fromKey(String key) {
    for (final privilege in values) {
      if (privilege.key == key) return privilege;
    }

    return null;
  }

  /// Reads the `privileges` field of a `superAdmins` document.
  static Set<AdminPrivilege> parse(Object? raw) {
    if (raw is! Iterable) return const {};

    return {
      for (final item in raw)
        if (item is String && fromKey(item) != null) fromKey(item)!,
    };
  }

  /// The keys to store or send, deduplicated and in catalog order.
  static List<String> keysOf(Iterable<AdminPrivilege> privileges) {
    final wanted = privileges.toSet();

    return [
      for (final privilege in values)
        if (wanted.contains(privilege)) privilege.key,
    ];
  }
}
