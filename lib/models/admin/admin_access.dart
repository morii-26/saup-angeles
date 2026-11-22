import '/models/admin/admin_privilege.dart';
import '/utils/super_admin_tabs.dart';

/// What the signed-in Super Admin dashboard account may open and do.
///
/// One place decides it, so the sidebar, the open tab, the header and the
/// background streams cannot disagree:
///  * Dashboard and Profile are open to every account.
///  * Every other tab opens only with the privilege that names it (see
///    [AdminPrivilege.tab]).
///  * Admin Accounts (creating sub-role accounts) is the primary Super
///    Admin's alone: it is not a privilege anyone can be given.
///
/// This only decides what the app SHOWS. The data itself is protected by
/// firestore.rules and the Cloud Functions, which apply the same privilege
/// keys, so a hand-made client gets nothing extra.
class AdminAccess {
  final bool isPrimary;
  final Set<AdminPrivilege> privileges;

  const AdminAccess({required this.isPrimary, this.privileges = const {}});

  /// Nobody signed in: nothing but the two always-open tabs.
  static const none = AdminAccess(isPrimary: false);

  /// Every tab, in sidebar order.
  static const List<int> _allTabs = [
    SuperAdminTabs.overview,
    SuperAdminTabs.dispatchers,
    SuperAdminTabs.adminAccounts,
    SuperAdminTabs.emergencyServices,
    SuperAdminTabs.userVerification,
    SuperAdminTabs.guardianConsent,
    SuperAdminTabs.prankAppeals,
    SuperAdminTabs.allReports,
    SuperAdminTabs.globalMap,
    SuperAdminTabs.auditLogs,
    SuperAdminTabs.backup,
    SuperAdminTabs.profile,
  ];

  bool can(AdminPrivilege privilege) =>
      isPrimary || privileges.contains(privilege);

  /// Whether this account may open [tab].
  bool canOpenTab(int tab) {
    if (tab == SuperAdminTabs.overview || tab == SuperAdminTabs.profile) {
      return true;
    }

    if (tab == SuperAdminTabs.adminAccounts) return isPrimary;

    for (final privilege in AdminPrivilege.values) {
      if (privilege.tab == tab) return can(privilege);
    }

    // A tab nobody has defined: closed.
    return false;
  }

  /// The tabs to show in the sidebar, in order.
  List<int> get visibleTabs => [
        for (final tab in _allTabs)
          if (canOpenTab(tab)) tab,
      ];

  /// [tab] if it may be opened, otherwise Dashboard.
  int resolveTab(int tab) => canOpenTab(tab) ? tab : SuperAdminTabs.overview;

  @override
  bool operator ==(Object other) =>
      other is AdminAccess &&
      other.isPrimary == isPrimary &&
      other.privileges.length == privileges.length &&
      other.privileges.containsAll(privileges);

  @override
  int get hashCode => Object.hash(isPrimary, privileges.length);
}
