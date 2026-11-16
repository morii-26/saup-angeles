import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Plays the "new report" alert.
abstract class NewReportSound {
  /// Plays the alert from the start. Never throws: a browser that blocks
  /// audio until the page has been clicked just means no sound.
  Future<void> play();

  Future<void> dispose();
}

/// Bundled asset (see pubspec.yaml), relative to `assets/`.
const String kNewReportSoundAsset = 'sounds/new_report.mp3';

class AudioPlayersNewReportSound implements NewReportSound {
  AudioPlayer? _player;

  AudioPlayer get _ensurePlayer {
    return _player ??= AudioPlayer()
      ..setReleaseMode(ReleaseMode.stop)
      ..setPlayerMode(PlayerMode.lowLatency);
  }

  @override
  Future<void> play() async {
    try {
      final player = _ensurePlayer;

      // Two reports in quick succession restart the clip instead of
      // stacking, and a clip that already finished plays again.
      await player.stop();
      await player.play(AssetSource(kNewReportSoundAsset), volume: 1.0);
    } catch (e) {
      debugPrint('[NEW REPORT SOUND] Could not play the alert: $e');
    }
  }

  @override
  Future<void> dispose() async {
    final player = _player;
    _player = null;

    await player?.dispose();
  }
}

final newReportSoundProvider = Provider<NewReportSound>((ref) {
  final sound = AudioPlayersNewReportSound();

  ref.onDispose(sound.dispose);

  return sound;
});
