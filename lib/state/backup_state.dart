enum BackupBusy {
  none,
  creating,
  previewing,
  restoring,
  deleting,
  downloading,
  savingSchedule,
}

class BackupState {
  final BackupBusy busy;

  /// The backup the current action is working on (disables only its row).
  final String? busyBackupId;

  const BackupState({this.busy = BackupBusy.none, this.busyBackupId});

  bool get isBusy => busy != BackupBusy.none;

  BackupState copyWith({BackupBusy? busy, String? busyBackupId, bool clearId = false}) {
    return BackupState(
      busy: busy ?? this.busy,
      busyBackupId: clearId ? null : (busyBackupId ?? this.busyBackupId),
    );
  }
}
