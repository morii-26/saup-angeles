/// Indices of the Super Admin sidebar tabs. Must match the order of the nav
/// items and the view switch in super_admin_dashboard.dart.
abstract final class SuperAdminTabs {
  static const overview = 0;
  static const dispatchers = 1;

  /// Sub-role accounts and their privileges. Only the primary Super Admin
  /// manages them.
  static const adminAccounts = 2;
  static const emergencyServices = 3;
  static const userVerification = 4;
  static const guardianConsent = 5;
  static const prankAppeals = 6;
  static const allReports = 7;
  static const globalMap = 8;
  static const auditLogs = 9;
  static const backup = 10;
  static const profile = 11;
}
