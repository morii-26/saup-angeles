import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_notification.dart';
import '/providers/admin/admin_banner_provider.dart';
import '/utils/admin/admin_notification_style.dart';
import '/utils/app_colors.dart';

/// Banners that slide in from the top of the Super Admin dashboard when a
/// notification arrives, show its title and message, and slide out again
/// after a few seconds (or when closed). Pass it as the DashboardShell
/// `overlay`, inside a Stack:
///
/// ```dart
/// overlay: Positioned.fill(
///   child: Stack(children: [AdminNotificationBannerStack(onOpen: ...)]),
/// ),
/// ```
///
/// It does not block the page: only the banners themselves take clicks.
class AdminNotificationBannerStack extends ConsumerWidget {
  const AdminNotificationBannerStack({super.key, required this.onOpen});

  /// Called when a banner is clicked (it then closes).
  final void Function(AdminNotification notification) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banners = ref.watch(adminBannerProvider);

    if (banners.isEmpty) return const SizedBox.shrink();

    return Positioned(
      top: 12,
      left: 0,
      right: 0,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 552),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final n in banners)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _Banner(key: ValueKey(n.id), notification: n, onOpen: onOpen),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends ConsumerStatefulWidget {
  const _Banner({super.key, required this.notification, required this.onOpen});

  final AdminNotification notification;
  final void Function(AdminNotification notification) onOpen;

  @override
  ConsumerState<_Banner> createState() => _BannerState();
}

class _BannerState extends ConsumerState<_Banner> {
  static const _visibleFor = Duration(seconds: 6);
  static const _slide = Duration(milliseconds: 320);

  bool _shown = false;
  bool _closing = false;
  Timer? _timer;

  /// No motion for people who turned animations off.
  Duration get _slideFor =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : _slide;

  @override
  void initState() {
    super.initState();
    // Start the slide-in on the next frame, so it animates from off-screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
    _startTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer(_visibleFor, _close);
  }

  void _close() {
    if (!mounted || _closing) return;

    _closing = true;
    _timer?.cancel();
    setState(() => _shown = false);

    // Remove it from state once the slide-out has been seen.
    Future.delayed(_slideFor, () {
      if (!mounted) return;
      ref.read(adminBannerProvider.notifier).dismiss(widget.notification.id);
    });
  }

  void _open() {
    widget.onOpen(widget.notification);
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.notification;
    final style = adminNotificationStyleFor(n);

    return MouseRegion(
      // Reading it? Keep it up until the pointer leaves.
      onEnter: (_) {
        if (!_closing) _timer?.cancel();
      },
      onExit: (_) {
        if (!_closing) _startTimer();
      },
      child: AnimatedSlide(
        duration: _slideFor,
        curve: Curves.easeOutCubic,
        offset: _shown ? Offset.zero : const Offset(0, -1.6),
        child: AnimatedOpacity(
          duration: _slideFor,
          opacity: _shown ? 1 : 0,
          child: Semantics(
            liveRegion: true,
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(12),
              color: Colors.white,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _open,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: style.color, width: 4),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: style.color.withValues(alpha: 0.12),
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
                              style.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: style.color,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              n.message,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
                                color: AppColors.text1,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: 'Dismiss',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: _close,
                          child: const Padding(
                            padding: EdgeInsets.all(4),
                            child: Icon(
                              Icons.close_rounded,
                              size: 16,
                              color: AppColors.text2,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
