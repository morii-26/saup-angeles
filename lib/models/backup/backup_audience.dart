import 'backup_record.dart';

/// Who is looking at the Backup & Restore screen, and so what they may see
/// and back up. Mirrors the server rules in functions/backup.js.
///
///  * Super Admin: every backup; reports and audit logs.
///  * Dispatcher: only their own station's backups; reports only.
class BackupAudience {
  final bool isSuperAdmin;

  /// The dispatcher's station (empty for a Super Admin).
  final String serviceID;

  const BackupAudience.superAdmin()
      : isSuperAdmin = true,
        serviceID = '';

  const BackupAudience.dispatcher(this.serviceID) : isSuperAdmin = false;

  /// A dispatcher without an agency cannot use backups.
  bool get isUsable => isSuperAdmin || serviceID.isNotEmpty;

  List<BackupPart> get allowedParts => isSuperAdmin
      ? const [BackupPart.reports, BackupPart.audits]
      : const [BackupPart.reports];

  @override
  bool operator ==(Object other) =>
      other is BackupAudience &&
      other.isSuperAdmin == isSuperAdmin &&
      other.serviceID == serviceID;

  @override
  int get hashCode => Object.hash(isSuperAdmin, serviceID);
}
