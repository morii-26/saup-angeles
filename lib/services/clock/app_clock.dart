import 'package:flutter/foundation.dart';

/// How the app decides what "now" is.
enum ClockMode {
  /// Real time from the network (the server's clock), so a wrong device clock
  /// does not matter. Falls back to the device clock if the server can't be
  /// reached.
  network,

  /// A date and time the person typed in. Independent from the device clock.
  custom,
}

/// The shared clock setting, stored in Firestore at `system/appClock` so every
/// dashboard and the scheduled Cloud Functions use the same time. Only a Super
/// Admin can change it; no document means network time.
@immutable
class ClockSettings {
  const ClockSettings({
    this.mode = ClockMode.network,
    this.customOffsetMs = 0,
    this.frozenAtMs,
  });

  final ClockMode mode;

  /// Custom time minus real (server) time, in milliseconds, for a custom
  /// clock that keeps running.
  final int customOffsetMs;

  /// When set, the custom clock is stopped at this moment (epoch ms).
  final int? frozenAtMs;

  bool get isCustom => mode == ClockMode.custom;
  bool get isFrozen => isCustom && frozenAtMs != null;

  /// Field names match functions/app_clock.js.
  Map<String, Object?> toMap() => {
        'mode': mode.name,
        'offsetMs': customOffsetMs,
        'frozenAtMs': frozenAtMs,
      };

  /// Forgiving: a missing or unreadable document means network time.
  static ClockSettings fromMap(Map<String, dynamic>? map) {
    if (map == null || map['mode'] != ClockMode.custom.name) {
      return const ClockSettings();
    }

    return ClockSettings(
      mode: ClockMode.custom,
      customOffsetMs: (map['offsetMs'] as num?)?.toInt() ?? 0,
      frozenAtMs: (map['frozenAtMs'] as num?)?.toInt(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ClockSettings &&
      other.mode == mode &&
      other.customOffsetMs == customOffsetMs &&
      other.frozenAtMs == frozenAtMs;

  @override
  int get hashCode => Object.hash(mode, customOffsetMs, frozenAtMs);
}

/// The app's single source of time.
///
/// Use [AppClock.now] wherever the screen needs "the current date and time"
/// (relative times like "5m ago", today's schedule, filters, report dates).
///
/// Use [AppClock.realNow] for anything that is compared with times written by
/// the server or by other devices (Firestore queries on server timestamps,
/// suspension deadlines, responder GPS ages) and for times saved to the
/// database. It is network time and is never changed by a custom clock.
///
/// Not for short timers (sign-in lockout, rate limits): those keep using the
/// plain device clock, since only elapsed time matters there.
class AppClock {
  AppClock._();

  static final AppClock instance = AppClock._();

  ClockSettings _settings = const ClockSettings();

  /// Network time minus device time, in milliseconds. 0 until the first
  /// successful sync (and whenever the server can't be reached).
  int _networkOffsetMs = 0;

  ClockSettings get settings => _settings;
  int get networkOffsetMs => _networkOffsetMs;

  void applySettings(ClockSettings settings) => _settings = settings;

  void applyNetworkOffset(int offsetMs) => _networkOffsetMs = offsetMs;

  /// The app's current date and time (custom when the person set one).
  static DateTime now() => instance.current;

  /// Real, network-corrected time. Never affected by a custom clock.
  static DateTime realNow() => instance.real;

  DateTime get real => DateTime.fromMillisecondsSinceEpoch(
        DateTime.now().millisecondsSinceEpoch + _networkOffsetMs,
      );

  DateTime get current {
    final s = _settings;

    if (!s.isCustom) return real;

    final frozen = s.frozenAtMs;

    if (frozen != null) return DateTime.fromMillisecondsSinceEpoch(frozen);

    return DateTime.fromMillisecondsSinceEpoch(
      real.millisecondsSinceEpoch + s.customOffsetMs,
    );
  }
}
