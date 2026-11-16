import '/models/backup/backup_audience.dart';
import '/models/backup/backup_record.dart';

abstract class BackupRepository {
  /// Newest first. A Super Admin sees every backup; a dispatcher only their
  /// own station's (firestore.rules enforce the same).
  Stream<List<BackupRecord>> watchBackups(BackupAudience audience);

  Future<void> createBackup(Set<BackupPart> parts);

  /// With [dryRun] nothing is changed: the result only says what would be.
  Future<RestoreResult> restore({
    required String backupId,
    required Set<BackupPart> parts,
    required RestoreMode mode,
    required bool dryRun,
  });

  Future<BackupDownloadLink> downloadLink(String backupId);

  Future<void> deleteBackup(String backupId);
}
