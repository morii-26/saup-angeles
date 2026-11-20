import '/utils/epoch_millis.dart';
import 'backup_audience.dart';

/// How the daily automatic backup is doing, for the status card.
enum BackupHealth {
  /// No automatic backup has run for this scope yet.
  never,

  /// A run is in progress right now.
  running,

  /// The last run succeeded and is recent enough.
  ok,

  /// The last run failed; the next hourly run retries it.
  failed,

  /// The last success is old and nothing failed: the schedule may not be
  /// running (only judged while the clock is the real one).
  overdue,
}

/// One row of `backup_status` (written only by functions/daily_backup.js):
/// the daily automatic backup of one scope, the whole system for a Super
/// Admin or one station for a dispatcher.
///
/// Every field is read leniently; a missing or odd value is simply "unknown".
class BackupStatus {
  const BackupStatus({
    this.lastResult = '',
    this.lastAttemptAt,
    this.lastSuccessAt,
    this.lastSuccessDate = '',
    this.lastBackupId,
    this.lastError = '',
    this.runningSince,
    this.scheduledHour = defaultHour,
    this.keepDaily = defaultKeep,
    this.lastSizeBytes = 0,
  });

  /// Mirrors BACKUP_HOUR / KEEP_DAILY in functions/daily_backup_logic.js,
  /// used until the first run writes the real values. 0 = 12:00 AM.
  static const defaultHour = 0;
  static const defaultKeep = 14;

  /// A run that never reported back is not "running" after this long.
  static const runningStale = Duration(minutes: 30);

  /// No success for this long, with nothing failed, means it is overdue.
  static const overdueAfter = Duration(hours: 36);

  /// 'success', 'failed' or empty.
  final String lastResult;
  final DateTime? lastAttemptAt;
  final DateTime? lastSuccessAt;

  /// The app-clock date (yyyy-MM-dd, Philippine time) of the last success.
  final String lastSuccessDate;
  final String? lastBackupId;
  final String lastError;
  final DateTime? runningSince;

  /// The hour (Philippine time, app clock) from which the day's backup is
  /// due; 0 is 12:00 AM.
  final int scheduledHour;

  /// How many automatic backups are kept before the oldest is removed.
  final int keepDaily;
  final int lastSizeBytes;

  /// The state before anything has run: also what a missing document means.
  static const none = BackupStatus();

  /// An hour 0-23; anything else (or missing) is [defaultHour]. Unlike the
  /// other numbers, 0 is a valid value here.
  static int _hour(Object? v) =>
      v is num && v >= 0 && v <= 23 ? v.toInt() : defaultHour;

  factory BackupStatus.fromMap(Map<String, dynamic>? map) {
    if (map == null) return none;

    int number(String key, int fallback) {
      final v = map[key];

      return v is num && v > 0 ? v.toInt() : fallback;
    }

    String text(String key) {
      final v = map[key];

      return v is String ? v.trim() : '';
    }

    return BackupStatus(
      lastResult: text('lastStatus'),
      lastAttemptAt: parseEpochDateTime(map['lastAttemptAt']),
      lastSuccessAt: parseEpochDateTime(map['lastSuccessAt']),
      lastSuccessDate: text('lastSuccessDate'),
      lastBackupId: text('lastBackupId').isEmpty ? null : text('lastBackupId'),
      lastError: text('lastError'),
      runningSince: parseEpochDateTime(map['runningSince']),
      scheduledHour: _hour(map['scheduledHour']),
      keepDaily: number('keepDaily', defaultKeep),
      lastSizeBytes: number('lastSizeBytes', 0),
    );
  }

  bool isRunning(DateTime realNow) {
    final since = runningSince;

    return since != null && realNow.difference(since) < runningStale;
  }

  /// [customClock] is true while the dashboards run on a custom date and
  /// time: real elapsed time then says nothing about the schedule, so
  /// "overdue" is not judged.
  BackupHealth health(DateTime realNow, {bool customClock = false}) {
    if (isRunning(realNow)) return BackupHealth.running;
    if (lastResult == 'failed') return BackupHealth.failed;

    final success = lastSuccessAt;
    if (success == null) return BackupHealth.never;

    if (!customClock && realNow.difference(success) > overdueAfter) {
      return BackupHealth.overdue;
    }

    return BackupHealth.ok;
  }

  /// "12:00 AM", from [scheduledHour].
  String get hourLabel {
    final h = scheduledHour % 24;
    final hour12 = h % 12 == 0 ? 12 : h % 12;

    return '$hour12:00 ${h < 12 ? 'AM' : 'PM'}';
  }

  /// When the next automatic backup runs, by the app clock (the schedule
  /// follows it, in Philippine time like every other scheduled job). The
  /// server looks hourly, so "due" means "within the hour".
  String nextRunLabel(DateTime appNow) {
    final ph = appNow.toUtc().add(const Duration(hours: 8));
    final today = '${ph.year.toString().padLeft(4, '0')}-'
        '${ph.month.toString().padLeft(2, '0')}-'
        '${ph.day.toString().padLeft(2, '0')}';

    if (lastSuccessDate == today) return 'Tomorrow at $hourLabel';
    if (ph.hour < scheduledHour) return 'Today at $hourLabel';

    return 'Due now: it runs within the hour';
  }
}

/// The document id of a scope's status: matches scopeKey() in
/// functions/backup.js.
String backupStatusKey(BackupAudience audience) =>
    audience.isSuperAdmin ? 'system' : 'station-${audience.serviceID}';
