import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Plays the "report updated" chime: a short, softer cue than the new-report
/// alarm (see new_report_sound.dart). It is used for
///
///  * an update to a report that is still being worked (not resolved), and
///  * a note or attachment a responder added to it.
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

  DateTime? _lastPlayed;

  @override
  Future<void> play() async {
    final now = DateTime.now();
    final last = _lastPlayed;

    if (last != null && now.difference(last) < _minGap) return;

    _lastPlayed = now;

    // A fresh player per chime: nothing is left over from an earlier clip,
    // and it frees itself when the clip ends.
    final player = AudioPlayer();

    try {
      debugPrint('[REPORT UPDATE SOUND] playing $kReportUpdateSoundAsset');

      await player.setReleaseMode(ReleaseMode.release);
      player.onPlayerComplete.first
          .then((_) => player.dispose())
          .catchError((_) {});

      await player.play(AssetSource(kReportUpdateSoundAsset), volume: 1.0);
    } catch (e, stackTrace) {
      // Most likely the browser blocking audio before any click, or the
      // asset missing from the build (needs a full restart after pubspec
      // changes, not a hot reload).
      debugPrint('[REPORT UPDATE SOUND] Could not play the chime: $e');
      debugPrint('$stackTrace');

      await player.dispose();
    }
  }
}

final reportUpdateSoundProvider = Provider<ReportUpdateSound>(
  (ref) => AudioPlayersReportUpdateSound(),
);
