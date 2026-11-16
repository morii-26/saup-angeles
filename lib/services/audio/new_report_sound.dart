import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Plays the "new report" alert.
abstract class NewReportSound {
  /// Plays the alert from the start. Never throws: a browser that blocks
  /// audio until the page has been clicked just means no sound.
  Future<void> play();
}

/// Bundled asset (see pubspec.yaml), relative to `assets/`.
const String kNewReportSoundAsset = 'sounds/new_report.mp3';

class AudioPlayersNewReportSound implements NewReportSound {
  /// Reports that arrive together share one sound.
  static const _minGap = Duration(seconds: 1);

  DateTime? _lastPlayed;

  @override
  Future<void> play() async {
    final now = DateTime.now();
    final last = _lastPlayed;

    if (last != null && now.difference(last) < _minGap) return;

    _lastPlayed = now;

    // A fresh player per alert: nothing is left over from an earlier clip,
    // and it frees itself when the clip ends.
    final player = AudioPlayer();

    try {
      debugPrint('[NEW REPORT SOUND] playing $kNewReportSoundAsset');

      await player.setReleaseMode(ReleaseMode.release);
      player.onPlayerComplete.first
          .then((_) => player.dispose())
          .catchError((_) {});

      await player.play(AssetSource(kNewReportSoundAsset), volume: 1.0);
    } catch (e, stackTrace) {
      // Most likely the browser blocking audio before any click, or the
      // asset missing from the build (needs a full restart after pubspec
      // changes, not a hot reload).
      debugPrint('[NEW REPORT SOUND] Could not play the alert: $e');
      debugPrint('$stackTrace');

      await player.dispose();
    }
  }
}

final newReportSoundProvider = Provider<NewReportSound>(
  (ref) => AudioPlayersNewReportSound(),
);
