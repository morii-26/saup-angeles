import 'package:cloud_firestore/cloud_firestore.dart';

import 'audit_action.dart';

/// One `audit_logs` document, as the Super Admin reads it.
class AuditLogEntry {
  final String eventId;
  final String action;
  final String category;
  final String actorId;
  final String actorType;
  final String authType;
  final String source;
  final String? targetId;
  final String? targetType;
  final Map<String, dynamic> metadata;

  /// Field-by-field changes on update entries: `{field: {from, to}}` for the
  /// fields the server tracks values for, or `{field: {changed: true}}` for
  /// the rest. Empty for entries that carry none.
  final Map<String, dynamic> changes;

  /// Server time. Null only for a not-yet-acknowledged local write.
  final DateTime? createdAt;

  const AuditLogEntry({
    required this.eventId,
    required this.action,
    required this.category,
    required this.actorId,
    required this.actorType,
    required this.authType,
    required this.source,
    required this.targetId,
    required this.targetType,
    required this.metadata,
    this.changes = const {},
    required this.createdAt,
  });

  factory AuditLogEntry.fromMap(Map<String, dynamic> map, String documentId) {
    final created = map['createdAt'];
    final meta = map['metadata'];
    final changed = map['changes'];

    return AuditLogEntry(
      eventId: (map['eventId'] as String?) ?? documentId,
      action: (map['action'] as String?) ?? '',
      category: (map['category'] as String?) ?? '',
      actorId: (map['actorId'] as String?) ?? '',
      actorType: (map['actorType'] as String?) ?? 'unknown',
      authType: (map['authType'] as String?) ?? 'unknown',
      source: (map['source'] as String?) ?? '',
      targetId: map['targetId'] as String?,
      targetType: map['targetType'] as String?,
      metadata: meta is Map ? Map<String, dynamic>.from(meta) : const {},
      changes: changed is Map ? Map<String, dynamic>.from(changed) : const {},
      createdAt: created is Timestamp ? created.toDate() : null,
    );
  }

  /// Friendly action name, or the raw code for one this build doesn't know.
  String get actionLabel => AuditAction.fromCode(action)?.label ?? action;

  /// Name stored at write time (survives renames and deleted accounts).
  String get actorName => (metadata['actorName'] as String?) ?? '';

  String? get referenceNumber => metadata['referenceNumber'] as String?;
}
