import '/utils/epoch_millis.dart';
import 'backup_audience.dart';

/// How the daily automatic backup is doing, for the status card.
enum BackupHealth {
  /// No automatic backup has run for this scope yet.
  never,

  /// A run is in progress right now.
  running,

  /// Automatic backups are turned off for this scope.
  disabled,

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
    this.lastSuccessAppAt,
    this.lastSuccessDate = '',
    this.lastBackupId,
    this.lastError = '',
    this.runningSince,
    this.autoEnabled = defaultEnabled,
    this.scheduledHour = defaultHour,
    this.scheduledMinute = defaultMinute,
    this.keepDaily = defaultKeep,
    this.lastSizeBytes = 0,
  });

  /// Mirrors BACKUP_HOUR / KEEP_DAILY in functions/daily_backup_logic.js,
  /// used until the first run writes the real values. 0 = 12:00 AM.
  static const defaultHour = 0;
  static const defaultMinute = 0;
  static const defaultKeep = 14;

  /// Automatic backups are on until someone turns them off.
  static const defaultEnabled = true;

  /// How often the server looks (CHECK_EVERY_MINUTES in
  /// functions/daily_backup_logic.js): the chosen time is met within this.
  static const checkEveryMinutes = 5;

  /// A run that never reported back is not "running" after this long.
  static const runningStale = Duration(minutes: 30);

  /// No success for this long, with nothing failed, means it is overdue.
  static const overdueAfter = Duration(hours: 36);

  /// 'success', 'failed' or empty.
  final String lastResult;
  final DateTime? lastAttemptAt;
  final DateTime? lastSuccessAt;

  /// The last success by the dashboard clock (custom date and time when one
  /// is set). Missing on statuses written before this existed.
  final DateTime? lastSuccessAppAt;

  /// The app-clock date (yyyy-MM-dd, Philippine time) of the last success.
  final String lastSuccessDate;
  final String? lastBackupId;
  final String lastError;
  final DateTime? runningSince;

  /// Whether the daily automatic backup is on. Changed with the
  /// setBackupSchedule function, never written by the app directly.
  final bool autoEnabled;

  /// The time of day (Philippine time, app clock) from which the day's
  /// backup is due; hour 0, minute 0 is 12:00 AM.
  final int scheduledHour;
  final int scheduledMinute;

  /// How many automatic backups are kept before the oldest is removed.
  final int keepDaily;
  final int lastSizeBytes;

  /// The state before anything has run: also what a missing document means.
  static const none = BackupStatus();

  /// An hour 0-23; anything else (or missing) is [defaultHour]. Unlike the
  /// other numbers, 0 is a valid value here.
  static int _hour(Object? v) =>
      v is num && v >= 0 && v <= 23 ? v.toInt() : defaultHour;

  static int _minute(Object? v) =>
      v is num && v >= 0 && v <= 59 ? v.toInt() : defaultMinute;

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
      lastSuccessAppAt: parseEpochDateTime(map['lastSuccessAppAt']),
      lastSuccessDate: text('lastSuccessDate'),
      lastBackupId: text('lastBackupId').isEmpty ? null : text('lastBackupId'),
      lastError: text('lastError'),
      runningSince: parseEpochDateTime(map['runningSince']),
      autoEnabled: map['autoEnabled'] is bool
          ? map['autoEnabled'] as bool
          : defaultEnabled,
      scheduledHour: _hour(map['scheduledHour']),
      scheduledMinute: _minute(map['scheduledMinute']),
      keepDaily: number('keepDaily', defaultKeep),
      lastSizeBytes: number('lastSizeBytes', 0),
    );
  }

  /// The last success as the dashboards should show it: by the dashboard
  /// clock, else (older status) by the real clock.
  DateTime? get lastSuccessShown => lastSuccessAppAt ?? lastSuccessAt;

  bool isRunning(DateTime realNow) {
    final since = runningSince;

    return since != null && realNow.difference(since) < runningStale;
  }

  /// [customClock] is true while the dashboards run on a custom date and
  /// time: real elapsed time then says nothing about the schedule, so
  /// "overdue" is not judged.
  BackupHealth health(DateTime realNow, {bool customClock = false}) {
    if (isRunning(realNow)) return BackupHealth.running;
    if (!autoEnabled) return BackupHealth.disabled;
    if (lastResult == 'failed') return BackupHealth.failed;

    final success = lastSuccessAt;
    if (success == null) return BackupHealth.never;

    if (!customClock && realNow.difference(success) > overdueAfter) {
      return BackupHealth.overdue;
    }

    return BackupHealth.ok;
  }

  /// "2:30 PM" for 14:30.
  static String formatTime(int hour, int minute) {
    final h = hour % 24;
    final hour12 = h % 12 == 0 ? 12 : h % 12;

    return '$hour12:${minute.toString().padLeft(2, '0')} '
        '${h < 12 ? 'AM' : 'PM'}';
  }

  /// "12:00 AM", from [scheduledHour] and [scheduledMinute].
  String get timeLabel => formatTime(scheduledHour, scheduledMinute);

  static String _dateKey(DateTime ph) => '${ph.year.toString().padLeft(4, '0')}-'
      '${ph.month.toString().padLeft(2, '0')}-'
      '${ph.day.toString().padLeft(2, '0')}';

  /// When the next automatic backup runs, by the app clock (the schedule
  /// follows it, in Philippine time like every other scheduled job); null
  /// while automatic backups are off. Mirrors decideRun() on the server:
  /// the day's backup is due once the chosen time has passed and the app
  /// date has no successful backup yet.
  ///
  /// `at` holds the Philippine wall-clock fields in a UTC [DateTime].
  ({bool dueNow, bool today, DateTime at})? _next(DateTime appNow) {
    if (!autoEnabled) return null;

    final ph = appNow.toUtc().add(const Duration(hours: 8));
    final doneToday = lastSuccessDate == _dateKey(ph);
    final passed =
        ph.hour * 60 + ph.minute >= scheduledHour * 60 + scheduledMinute;
    final today = !doneToday && !passed;

    return (
      dueNow: !doneToday && passed,
      today: today,
      at: DateTime.utc(
        ph.year,
        ph.month,
        ph.day + (today ? 0 : 1),
        scheduledHour,
        scheduledMinute,
      ),
    );
  }

  /// "Today at 2:30 PM", "Tomorrow at 2:30 PM", or why there is no time.
  String nextRunLabel(DateTime appNow) {
    final next = _next(appNow);

    if (next == null) return 'Off: no automatic backup';
    if (next.dueNow) {
      return 'Due now: it runs within $checkEveryMinutes minutes';
    }

    return '${next.today ? 'Today' : 'Tomorrow'} at $timeLabel';
  }

  /// "Sat, Nov 21" for the date of the next run; null when it is off or due
  /// right now.
  String? nextRunDate(DateTime appNow) {
    final next = _next(appNow);

    if (next == null || next.dueNow) return null;

    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    final at = next.at;

    return '${days[at.weekday - 1]}, ${months[at.month - 1]} ${at.day}';
  }
}

/// The document id of a scope's status: matches scopeKey() in
/// functions/backup.js.
String backupStatusKey(BackupAudience audience) =>
    audience.isSuperAdmin ? 'system' : 'station-${audience.serviceID}';
