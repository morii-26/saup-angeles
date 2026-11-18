import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:video_player/video_player.dart';

import '/models/report_attachment_model.dart';
import '/utils/app_colors.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Renders every attachment of a report, grouped by kind:
/// image grid (tap to enlarge), video players, audio players.
class ReportMediaSection extends StatelessWidget {
  final List<dynamic> attachments;

  const ReportMediaSection({super.key, required this.attachments});

  @override
  Widget build(BuildContext context) {
    final parsed = attachments
        .map(ReportAttachment.tryParse)
        .whereType<ReportAttachment>()
        .toList();

    if (parsed.isEmpty) {
      return const Text(
        'No attachments',
        style: TextStyle(fontSize: 13, color: AppColors.text3),
      );
    }

    final images = parsed.where((a) => a.kind == AttachmentKind.image).toList();
    final videos = parsed.where((a) => a.kind == AttachmentKind.video).toList();
    final audios = parsed.where((a) => a.kind == AttachmentKind.audio).toList();
    final others =
        parsed.where((a) => a.kind == AttachmentKind.unknown).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (images.isNotEmpty) ...[
          _SubHeader('Images (${images.length})'),
          _ImageGrid(images: images),
          const SizedBox(height: 16),
        ],
        if (videos.isNotEmpty) ...[
          _SubHeader('Videos (${videos.length})'),
          for (final video in videos)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: NetworkMediaPlayer(
                key: ValueKey(video.url),
                attachment: video,
                isVideo: true,
              ),
            ),
          const SizedBox(height: 4),
        ],
        if (audios.isNotEmpty) ...[
          _SubHeader('Audio (${audios.length})'),
          for (final audio in audios)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: NetworkMediaPlayer(
                key: ValueKey(audio.url),
                attachment: audio,
                isVideo: false,
              ),
            ),
          const SizedBox(height: 4),
        ],
        if (others.isNotEmpty) ...[
          _SubHeader('Other files (${others.length})'),
          for (final other in others)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: SelectableText(
                other.name ?? other.url,
                style: const TextStyle(fontSize: 12, color: AppColors.text2),
              ),
            ),
        ],
      ],
    );
  }
}

class _SubHeader extends StatelessWidget {
  final String text;

  const _SubHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.text2,
        ),
      ),
    );
  }
}

// ─── Images ────────────────────────────────────────────────────────────────

class _ImageGrid extends StatelessWidget {
  final List<ReportAttachment> images;

  const _ImageGrid({required this.images});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 170,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: images.length,
      itemBuilder: (context, index) {
        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () {
            showAppDialog<void>(
              context: context,
              builder: (_) =>
                  _ImageLightbox(images: images, initialIndex: index),
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              images[index].url,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, progress) {
                if (progress == null) return child;

                final total = progress.expectedTotalBytes;

                return Container(
                  color: AppColors.dashBg,
                  alignment: Alignment.center,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    value: total == null
                        ? null
                        : progress.cumulativeBytesLoaded / total,
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) {
                // Check your browser console (F12) for this line — it names
                // the real reason (CORS, wrong Content-Type, 404, etc.)
                // instead of the generic broken-image icon hiding it.
                debugPrint(
                  'ReportMediaSection: image failed to load '
                  '${images[index].url} — $error',
                );
                return const _ImageError();
              },
            ),
          ),
        );
      },
    );
  }
}

class _ImageError extends StatelessWidget {
  const _ImageError();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.dashBg,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: const [
          Icon(Icons.broken_image_outlined, color: AppColors.text3, size: 22),
          SizedBox(height: 4),
          Text(
            'Failed to load',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 10, color: AppColors.text3),
          ),
        ],
      ),
    );
  }
}

class _ImageLightbox extends StatefulWidget {
  final List<ReportAttachment> images;
  final int initialIndex;

  const _ImageLightbox({required this.images, required this.initialIndex});

  @override
  State<_ImageLightbox> createState() => _ImageLightboxState();
}

class _ImageLightboxState extends State<_ImageLightbox> {
  late int _index = widget.initialIndex;

  void _go(int delta) {
    setState(() {
      _index = (_index + delta).clamp(0, widget.images.length - 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final image = widget.images[_index];
    final hasMany = widget.images.length > 1;

    // The title bar moves the window; the picture itself pans and zooms.
    return AppDialogShell(
      title: hasMany
          ? 'Photo ${_index + 1} of ${widget.images.length}'
          : 'Photo',
      icon: Icons.image_outlined,
      size: AppDialogSize.wide,
      scrollBody: false,
      bodyPadding: EdgeInsets.zero,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.62,
        child: ColoredBox(
          color: Colors.black,
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  child: Center(
                    child: Image.network(
                      image.url,
                      key: ValueKey(image.url),
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) {
                        debugPrint(
                          'ReportMediaSection: lightbox image failed to load '
                          '${image.url} — $error',
                        );
                        return const Icon(
                          Icons.broken_image_outlined,
                          color: Colors.white54,
                          size: 48,
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (hasMany) ...[
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: 'Previous',
                      icon: const Icon(Icons.chevron_left,
                          color: Colors.white, size: 32),
                      onPressed: _index > 0 ? () => _go(-1) : null,
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Next',
                      icon: const Icon(Icons.chevron_right,
                          color: Colors.white, size: 32),
                      onPressed: _index < widget.images.length - 1
                          ? () => _go(1)
                          : null,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Video / audio ─────────────────────────────────────────────────────────
//
// One player for both: `video_player` on web uses an HTML media element,
// which plays audio-only URLs too. Audio just skips the video surface.

/// Inline audio / video player for one network file. Also used for the
/// responder's uploads (see responder_collaboration_sections.dart).
class NetworkMediaPlayer extends StatefulWidget {
  final ReportAttachment attachment;
  final bool isVideo;

  /// Tallest the inline video surface may be. Compact by default so several
  /// videos do not push the other report details off screen; the full-screen
  /// button is the way to inspect one closely.
  final double maxVideoHeight;

  /// Shows the full-screen button over the video. Videos only.
  final bool allowFullScreen;

  const NetworkMediaPlayer({
    super.key,
    required this.attachment,
    required this.isVideo,
    this.maxVideoHeight = 180,
    this.allowFullScreen = true,
  });

  @override
  State<NetworkMediaPlayer> createState() => _NetworkMediaPlayerState();
}

class _NetworkMediaPlayerState extends State<NetworkMediaPlayer> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _failed = false;

  // True while the full-screen dialog is showing this same controller. The
  // inline surface steps aside meanwhile, because one controller should not
  // be drawn by two video views at once (on web both are HTML elements).
  bool _fullScreen = false;

  @override
  void initState() {
    super.initState();

    final uri = Uri.tryParse(widget.attachment.url);

    if (uri == null) {
      _failed = true;
      return;
    }

    final controller = VideoPlayerController.networkUrl(uri);
    _controller = controller;

    controller.initialize().then((_) {
      if (!mounted) return;
      setState(() => _initialized = true);
    }).catchError((Object error) {
      debugPrint(
        'ReportMediaSection: ${widget.isVideo ? "video" : "audio"} failed '
        'to load ${widget.attachment.url} — $error',
      );
      if (!mounted) return;
      setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _openFullScreen() async {
    final controller = _controller;

    if (controller == null || _fullScreen) return;

    setState(() => _fullScreen = true);

    // Same controller, so position and play/pause carry over both ways.
    await showAppDialog<void>(
      context: context,
      barrierColor: Colors.black,
      useSafeArea: false,
      builder: (_) => _FullScreenVideoDialog(
        controller: controller,
        title: widget.attachment.name,
      ),
    );

    if (mounted) setState(() => _fullScreen = false);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;

    if (_failed || controller == null) {
      return _PlayerFrame(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.isVideo
                    ? "Couldn't load this video."
                    : "Couldn't load this audio.",
                style: const TextStyle(fontSize: 13, color: AppColors.text2),
              ),
              const SizedBox(height: 4),
              SelectableText(
                widget.attachment.url,
                style: const TextStyle(fontSize: 11, color: AppColors.text3),
              ),
            ],
          ),
        ),
      );
    }

    if (!_initialized) {
      return _PlayerFrame(
        child: SizedBox(
          height: widget.isVideo ? widget.maxVideoHeight : 56,
          child: const Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      );
    }

    return _PlayerFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.isVideo)
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: widget.maxVideoHeight),
              child: Stack(
                children: [
                  Container(
                    color: Colors.black,
                    alignment: Alignment.center,
                    child: _fullScreen
                        ? const Text(
                            'Playing in full screen',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.white70,
                            ),
                          )
                        : AspectRatio(
                            aspectRatio: controller.value.aspectRatio == 0
                                ? 16 / 9
                                : controller.value.aspectRatio,
                            child: VideoPlayer(controller),
                          ),
                  ),
                  if (widget.allowFullScreen && !_fullScreen)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Full screen',
                          iconSize: 20,
                          visualDensity: VisualDensity.compact,
                          color: Colors.white,
                          icon: const Icon(Icons.fullscreen),
                          onPressed: _openFullScreen,
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Row(
                children: [
                  const Icon(Icons.mic_none, size: 16, color: AppColors.text2),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      widget.attachment.name ?? 'Voice recording',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.text2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          _PlaybackBar(controller: controller),
        ],
      ),
    );
  }
}

class _PlayerFrame extends StatelessWidget {
  final Widget child;

  const _PlayerFrame({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}

/// Edge-to-edge viewer for one already-loaded video. Click the picture to
/// play/pause; the button (or Esc) goes back to the report.
class _FullScreenVideoDialog extends StatelessWidget {
  final VideoPlayerController controller;
  final String? title;

  const _FullScreenVideoDialog({required this.controller, this.title});

  @override
  Widget build(BuildContext context) {
    final ratio = controller.value.aspectRatio == 0
        ? 16 / 9
        : controller.value.aspectRatio;

    void close() => Navigator.of(context).pop();

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): close},
      child: Focus(
        autofocus: true,
        child: Dialog.fullscreen(
          backgroundColor: Colors.black,
          child: Stack(
            children: [
              Column(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => controller.value.isPlaying
                          ? controller.pause()
                          : controller.play(),
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: ratio,
                          child: VideoPlayer(controller),
                        ),
                      ),
                    ),
                  ),
                  Theme(
                    data: ThemeData.dark(),
                    child: _PlaybackBar(
                      controller: controller,
                      textColor: Colors.white70,
                    ),
                  ),
                ],
              ),
              if (title != null && title!.isNotEmpty)
                Positioned(
                  top: 14,
                  left: 16,
                  right: 72,
                  child: Text(
                    title!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: Colors.white70),
                  ),
                ),
              Positioned(
                top: 6,
                right: 6,
                child: IconButton(
                  tooltip: 'Exit full screen (Esc)',
                  color: Colors.white,
                  icon: const Icon(Icons.fullscreen_exit),
                  onPressed: close,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaybackBar extends StatelessWidget {
  final VideoPlayerController controller;

  /// Time-label colour; the default suits the light report dialog.
  final Color? textColor;

  const _PlaybackBar({required this.controller, this.textColor});

  static String _format(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$minutes:$seconds' : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VideoPlayerValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final durationMs = value.duration.inMilliseconds;
        final positionMs = value.position.inMilliseconds.clamp(0, durationMs);
        final atEnd = durationMs > 0 && positionMs >= durationMs;

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            children: [
              IconButton(
                tooltip: value.isPlaying ? 'Pause' : 'Play',
                icon: Icon(
                  value.isPlaying
                      ? Icons.pause
                      : (atEnd ? Icons.replay : Icons.play_arrow),
                ),
                onPressed: () async {
                  if (value.isPlaying) {
                    await controller.pause();
                  } else {
                    if (atEnd) await controller.seekTo(Duration.zero);
                    await controller.play();
                  }
                },
              ),
              Expanded(
                child: Slider(
                  value: positionMs.toDouble(),
                  max: max(durationMs, 1).toDouble(),
                  onChanged: (v) =>
                      controller.seekTo(Duration(milliseconds: v.round())),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '${_format(value.position)} / ${_format(value.duration)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: textColor ?? AppColors.text2,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}