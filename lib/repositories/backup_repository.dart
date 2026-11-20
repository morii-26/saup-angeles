import '/models/backup/backup_audience.dart';
import '/models/backup/backup_record.dart';
import '/models/backup/backup_status.dart';

abstract class BackupRepository {
  /// Newest first. A Super Admin sees every backup; a dispatcher only their
  /// own station's (firestore.rules enforce the same).
  Stream<List<BackupRecord>> watchBackups(BackupAudience audience);

  /// How the daily automatic backup of this audience's scope is doing, live.
  /// Emits [BackupStatus.none] until the first automatic run has happened.
  Stream<BackupStatus> watchStatus(BackupAudience audience);

  /// Turns the signed-in person's automatic daily backup on or off and / or
  /// moves it to [hour]:[minute] (Philippine time, 0-23 and 0-59, sent
  /// together). The server decides the scope from who is calling: a Super
  /// Admin changes the system backup, a dispatcher their station's.
  Future<void> setSchedule({bool? enabled, int? hour, int? minute});

  Future<void> createBackup(Set<BackupPart> parts);

  /// With [dryRun] nothing is changed: the result only says what would be.
  Future<RestoreResult> restore({
    required String backupId,
    required Set<BackupPart> parts,
    required RestoreMode mode,
    required bool dryRun,
  });

  /// With [bundle] the download is ONE .zip holding the documents AND the
  /// photos / videos (when the backup has any); otherwise just the documents
  /// file.
  Future<BackupDownloadLink> downloadLink(
    String backupId, {
    bool bundle = false,
  });

  Future<void> deleteBackup(String backupId);
}
