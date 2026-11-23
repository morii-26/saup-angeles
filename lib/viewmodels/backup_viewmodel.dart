import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/backup/backup_record.dart';
import '/providers/backup_provider.dart';
import '/repositories/backup_repository.dart';
import '/services/backup/open_download.dart';
import '/state/backup_state.dart';

/// The outcome of a restore or a preview: a result, or a message to show.
class RestoreOutcome {
  final RestoreResult? result;
  final String? error;

  const RestoreOutcome.success(RestoreResult r)
      : result = r,
        error = null;
  const RestoreOutcome.failure(String message)
      : result = null,
        error = message;

  bool get ok => result != null;
}

/// Every method returns an error message for the person, or null on success
/// (same convention as the other admin ViewModels). The lists refresh by
/// themselves: the `backups` stream is live.
class BackupViewModel extends Notifier<BackupState> {
  @override
  BackupState build() => const BackupState();

  BackupRepository get _repo => ref.read(backupRepositoryProvider);

  Future<String?> createBackup(Set<BackupPart> parts) async {
    if (state.isBusy) return null;
    if (parts.isEmpty) return 'Choose what you want to back up.';

    state = state.copyWith(busy: BackupBusy.creating);

    try {
      await _repo.createBackup(parts);
      return null;
    } catch (e) {
      return _message(e, 'The backup could not be completed. Please try again.');
    } finally {
      _idle();
    }
  }

  /// Turns the automatic daily backup on or off.
  Future<String?> setAutoBackupEnabled(bool enabled) =>
      _saveSchedule(enabled: enabled);

  /// Moves the automatic daily backup to [hour]:[minute] (Philippine time).
  Future<String?> setAutoBackupTime(int hour, int minute) =>
      _saveSchedule(hour: hour, minute: minute);

  Future<String?> _saveSchedule({bool? enabled, int? hour, int? minute}) async {
    if (state.isBusy) {
      return 'Please wait for the current backup action to finish.';
    }

    state = state.copyWith(busy: BackupBusy.savingSchedule);

    try {
      await _repo.setSchedule(enabled: enabled, hour: hour, minute: minute);
      return null;
    } catch (e) {
      return _message(e, 'The schedule could not be saved. Please try again.');
    } finally {
      _idle();
    }
  }

  /// [dryRun] true = preview only, nothing is changed.
  Future<RestoreOutcome> restore(
    BackupRecord backup, {
    required Set<BackupPart> parts,
    required RestoreMode mode,
    required bool dryRun,
  }) async {
    if (state.isBusy) {
      return const RestoreOutcome.failure('Another action is still running.');
    }

    state = state.copyWith(
      busy: dryRun ? BackupBusy.previewing : BackupBusy.restoring,
      busyBackupId: backup.id,
    );

    try {
      final result = await _repo.restore(
        backupId: backup.id,
        parts: parts,
        mode: mode,
        dryRun: dryRun,
      );
      return RestoreOutcome.success(result);
    } catch (e) {
      return RestoreOutcome.failure(
        _message(e, 'The restore could not be completed. Please try again.'),
      );
    } finally {
      _idle();
    }
  }

  Future<String?> download(BackupRecord backup) async {
    if (state.isBusy) return null;

    state = state.copyWith(
      busy: BackupBusy.downloading,
      busyBackupId: backup.id,
    );

    try {
      // A backup with photos / videos downloads as one .zip that holds them.
      final link = await _repo.downloadLink(
        backup.id,
        bundle: backup.media.hasFiles,
      );
      await openDownload(link.url, link.filename);
      return null;
    } catch (e) {
      return _message(e, 'The download could not be started.');
    } finally {
      _idle();
    }
  }

  Future<String?> delete(BackupRecord backup) async {
    if (state.isBusy) return null;

    state = state.copyWith(
      busy: BackupBusy.deleting,
      busyBackupId: backup.id,
    );

    try {
      await _repo.deleteBackup(backup.id);
      return null;
    } catch (e) {
      return _message(e, 'The backup could not be deleted.');
    } finally {
      _idle();
    }
  }

  void _idle() {
    if (ref.mounted) {
      state = state.copyWith(busy: BackupBusy.none, clearId: true);
    }
  }

  /// The server's messages are already written for people; only the codes
  /// that carry no useful message get a fixed text.
  String _message(Object error, String fallback) {
    if (error is FirebaseFunctionsException) {
      switch (error.code) {
        case 'deadline-exceeded':
          return 'This is taking longer than expected. It may still be '
              'running: check the list in a minute before trying again.';
        case 'unauthenticated':
          return 'Your session has ended. Please sign in again.';
        case 'unavailable':
        case 'internal':
        case 'unknown':
          return fallback;
      }

      final message = error.message;
      if (message != null && message.trim().isNotEmpty) return message;
    }

    return fallback;
  }
}
