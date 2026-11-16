const Object _noChange = Object();

/// Audit entries older than this are not shown on the Audit Logs screen.
/// They are NOT deleted: they stay in Firestore, only the view is limited.
const kAuditVisibleWindow = Duration(hours: 24);

/// How far back the Audit Logs screen looks. [last24Hours] is the maximum
/// and the default; the shorter windows narrow it.
enum AuditTimeWindow {
  lastHour(Duration(hours: 1), 'Last hour'),
  last6Hours(Duration(hours: 6), 'Last 6 hours'),
  last24Hours(kAuditVisibleWindow, 'Last 24 hours');

  const AuditTimeWindow(this.duration, this.label);

  final Duration duration;
  final String label;
}

class AuditLogState {
  final String? category;
  final String? action; // an AuditAction code
  final String? actorType;
  final String? source;
  final AuditTimeWindow window;
  final String query;
  final int page; // zero-based
  final int pageSize;

  const AuditLogState({
    this.category,
    this.action,
    this.actorType,
    this.source,
    this.window = AuditTimeWindow.last24Hours,
    this.query = '',
    this.page = 0,
    this.pageSize = 20,
  });

  bool get hasActiveFilters =>
      category != null ||
      action != null ||
      actorType != null ||
      source != null ||
      window != AuditTimeWindow.last24Hours ||
      query.trim().isNotEmpty;

  AuditLogState copyWith({
    Object? category = _noChange,
    Object? action = _noChange,
    Object? actorType = _noChange,
    Object? source = _noChange,
    AuditTimeWindow? window,
    String? query,
    int? page,
  }) {
    return AuditLogState(
      category:
          identical(category, _noChange) ? this.category : category as String?,
      action: identical(action, _noChange) ? this.action : action as String?,
      actorType: identical(actorType, _noChange)
          ? this.actorType
          : actorType as String?,
      source: identical(source, _noChange) ? this.source : source as String?,
      window: window ?? this.window,
      query: query ?? this.query,
      page: page ?? this.page,
      pageSize: pageSize,
    );
  }
}
