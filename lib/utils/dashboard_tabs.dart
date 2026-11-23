/// Indices of the dashboard's sidebar tabs. Must match the order of the nav
/// items and the view switch in dashboard.dart. (Notifications is no longer a
/// tab: it lives in the header bell.)
abstract final class DashboardTabs {
  static const home = 0;
  static const liveIncidents = 1;
  static const responders = 2;
  static const schedule = 3;
  static const reports = 4;
  static const pranks = 5;
  static const backup = 6;
  static const profile = 7;
}