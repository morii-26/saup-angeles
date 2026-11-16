/// Numbers behind the dashboard home stat cards, all scoped to the signed-in
/// dispatcher's department.
///
/// A null count means "not loaded yet", so the UI can show a placeholder
/// instead of a misleading 0.
class DashboardStats {
  /// Reports with status != resolved.
  final int? activeReports;

  /// Active responders (isActive) currently on a call (isAvailable == false).
  final int? dispatchedUnits;

  /// Active responders who are on duty and free (isOnDuty and isAvailable).
  final int? availableUnits;

  /// Mean dispatch-to-resolution time of the current period of the selected
  /// time frame, or null when nothing was completed in it.
  final Duration? averageResponseTime;

  /// How many completed responses [averageResponseTime] is made of.
  final int responseTimeCount;

  /// False until the reports stream has delivered its first snapshot.
  final bool reportsLoaded;

  const DashboardStats({
    this.activeReports,
    this.dispatchedUnits,
    this.availableUnits,
    this.averageResponseTime,
    this.responseTimeCount = 0,
    this.reportsLoaded = false,
  });
}