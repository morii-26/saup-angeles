import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/services/audit/audit_logger_service.dart';

final auditLoggerProvider = Provider<AuditLoggerService>((ref) {
  return AuditLoggerService();
});
