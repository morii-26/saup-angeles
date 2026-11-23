import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Plays the "report updated" chime: a short, softer cue than the new-report
/// alarm (see new_report_sound.dart). It is used for
///
///  * an update to a report that is still being worked (not resolved),
///  * a note or attachment a responder added to it, and
///  * a report being cancelled.
///
/// It is a separate service, with its own asset and its own throttle, so the
/// two sounds can never silence or replace each other.
abstract class ReportUpdateSound {
  /// Plays the chime from the start. Never throws: a browser that blocks
  /// audio until the page has been clicked just means no sound.
  Future<void> play();
}

/// Bundled asset (see pubspec.yaml), relative to `assets/`.
const String kReportUpdateSoundAsset = 'sounds/report_update.mp3';

class AudioPlayersReportUpdateSound implements ReportUpdateSound {
  /// Updates that land together (a note and a file in one snapshot, or the
  /// notification and the document change that caused it) share one chime.
  static const _minGap = Duration(seconds: 1);

  /// A clip that has not finished by now is stuck (the browser never fired
  /// "ended", for example after the tab was throttled): it is released so no
  /// player is left behind.
  static const _maxClip = Duration(seconds: 15);

  DateTime? _lastPlayed;

  /// The one chime that may be sounding. Never more than one at a time, so
  /// chimes cannot stack into an overlapping or looping mess.
  AudioPlayer? _active;
  Timer? _watchdog;

  @override
  Future<void> play() async {
    final now = DateTime.now();
    final last = _lastPlayed;

    if (last != null && now.difference(last) < _minGap) return;

    _lastPlayed = now;

    // Cut a chime that is still running before starting the next one.
    final previous = _active;
    if (previous != null) await _release(previous);

    // A fresh player per chime: nothing is left over from an earlier clip,
    // and it frees itself when the clip ends.
    final player = AudioPlayer();
    _active = player;
    _watchdog = Timer(_maxClip, () => unawaited(_release(player)));

    try {
      debugPrint('[REPORT UPDATE SOUND] playing $kReportUpdateSoundAsset');

      await player.setReleaseMode(ReleaseMode.release);
      player.onPlayerComplete.first
          .then((_) => _release(player))
          .catchError((_) {});

      await player.play(AssetSource(kReportUpdateSoundAsset), volume: 1.0);
    } catch (e, stackTrace) {
      // Most likely the browser blocking audio before any click (autoplay
      // policy), or the asset missing from the build (needs a full restart
      // after pubspec changes, not a hot reload). Never rethrown: the banner
      // and the bell still carry the notification.
      debugPrint('[REPORT UPDATE SOUND] Could not play the chime: $e');
      debugPrint('$stackTrace');

      await _release(player);
    }
  }

  /// Frees [player] exactly once, however many paths (clip ended, watchdog,
  /// a newer chime, a failed start) reach it.
  Future<void> _release(AudioPlayer player) async {
    if (!identical(_active, player)) return;

    _active = null;
    _watchdog?.cancel();
    _watchdog = null;

    try {
      await player.dispose();
    } catch (_) {
      // Already gone.
    }
  }
}

final reportUpdateSoundProvider = Provider<ReportUpdateSound>(
  (ref) => AudioPlayersReportUpdateSound(),
);
