import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/notification_alert_model.dart';
import '/providers/notification_providers.dart';
import '/utils/app_colors.dart';
import '/utils/notification_style.dart';

/// Drop this into a [Stack] alongside your existing dashboard body, e.g.:
///
/// ```dart
/// body: Stack(
///   children: [
///     Row(...) // your existing sidebar + content row
///     const NotificationOverlayStack(),
///   ],
/// ),
/// ```
///
/// It positions itself in the top-right corner and floats new lifecycle
/// alerts (new report / dispatched / on scene / resolved) on top of
/// whichever tab is currently active, without touching that tab's state or
/// blocking input elsewhere on screen. Each banner auto-dismisses a few
/// seconds after it appears.
class NotificationOverlayStack extends ConsumerWidget {
  const NotificationOverlayStack({super.key});

  static const _maxVisible = 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overlays = ref.watch(
      notificationCenterProvider.select((s) => s.activeOverlays),
    );

    if (overlays.isEmpty) return const SizedBox.shrink();

    final visible = overlays.length > _maxVisible
        ? overlays.sublist(overlays.length - _maxVisible)
        : overlays;

    return Positioned(
      top: 16,
      right: 16,
      child: SizedBox(
        width: 340,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final alert in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _AlertBanner(key: ValueKey(alert.id), alert: alert),
              ),
          ],
        ),
      ),
    );
  }
}

class _AlertBanner extends ConsumerStatefulWidget {
  const _AlertBanner({super.key, required this.alert});

  final NotificationAlertModel alert;

  @override
  ConsumerState<_AlertBanner> createState() => _AlertBannerState();
}

class _AlertBannerState extends ConsumerState<_AlertBanner> {
  static const _visibleDuration = Duration(seconds: 4);
  static const _fadeDuration = Duration(milliseconds: 220);

  bool _visible = false;
  Timer? _autoDismissTimer;

  @override
  void initState() {
    super.initState();
    // Kick off the entrance animation on the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _visible = true);
    });
    _autoDismissTimer = Timer(_visibleDuration, _startExit);
  }

  @override
  void dispose() {
    _autoDismissTimer?.cancel();
    super.dispose();
  }

  void _startExit() {
    if (!mounted) return;
    _autoDismissTimer?.cancel();
    setState(() => _visible = false);
    // Let the fade/slide-out finish before actually removing the alert from
    // provider state, so the exit animation is visible.
    Future.delayed(_fadeDuration, () {
      if (!mounted) return;
      ref.read(notificationCenterProvider.notifier).dismissOverlay(widget.alert.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final alert = widget.alert;
    final style = notificationStyleFor(alert);

    return AnimatedSlide(
      duration: _fadeDuration,
      curve: Curves.easeOut,
      offset: _visible ? Offset.zero : const Offset(0.15, 0),
      child: AnimatedOpacity(
        duration: _fadeDuration,
        opacity: _visible ? 1 : 0,
        child: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(12),
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border(left: BorderSide(color: style.color, width: 4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: style.color.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(style.icon, color: style.color, size: 19),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        style.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: style.color,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        alert.message,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.text1,
                          height: 1.35,
                        ),
                      ),
                      if (alert.referenceNumber.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Ref: ${alert.referenceNumber}',
                          style: const TextStyle(fontSize: 11, color: AppColors.text2),
                        ),
                      ],
                    ],
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: _startExit,
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close_rounded, size: 16, color: AppColors.text2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}