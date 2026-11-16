import '/models/audit/audit_log_entry.dart';

abstract class AuditLogRepository {
  /// Most recent entries first, limited to those created within [within] of
  /// now (when the stream starts). Read-only: audit logs are append-only and
  /// the Super Admin can never edit or delete one.
  Stream<List<AuditLogEntry>> watchRecent({int limit, Duration within});
}
