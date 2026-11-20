import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/backup/backup_audience.dart';
import '/models/backup/backup_record.dart';
import '/models/backup/backup_status.dart';
import '/repositories/backup_repository.dart';
import '/repositories/firestore_backup_repository.dart';
import '/state/backup_state.dart';
import '/viewmodels/backup_viewmodel.dart';

final backupRepositoryProvider = Provider<BackupRepository>((ref) {
  return FirestoreBackupRepository();
});

/// The saved backups this audience may see (live).
final backupListProvider =
    StreamProvider.family<List<BackupRecord>, BackupAudience>((ref, audience) {
  return ref.watch(backupRepositoryProvider).watchBackups(audience);
});

/// The daily automatic backup's last run and next run for this audience.
final backupStatusProvider =
    StreamProvider.family<BackupStatus, BackupAudience>((ref, audience) {
  return ref.watch(backupRepositoryProvider).watchStatus(audience);
});

final backupViewModelProvider =
    NotifierProvider<BackupViewModel, BackupState>(BackupViewModel.new);
