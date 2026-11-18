import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/floating_window_provider.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Floating windows
//
// Report Details and Track Responder open as desktop-style windows instead of
// modal dialogs: any number can be open at once, each can be dragged by its
// header, clicking one brings it to the front, and the dashboard behind stays
// usable.
//
//  * [openFloatingWindow]   – opens (or focuses) a window.
//  * [FloatingWindowLayer]  – one OverlayEntry on the ROOT overlay holding
//    every window. It sits inside the Navigator's Overlay, so dialogs opened
//    from a window (assign responder, forward, …) still appear above it.
//  * [FloatingWindowScope]  – lets AppDialogShell know it is inside a window
//    (draw window chrome, drag by the header, close the window).
// ─────────────────────────────────────────────────────────────────────────────

OverlayEntry? _layerEntry;

/// Keeps every dialog IN FRONT of the floating windows.
///
/// The window layer is one overlay entry. Without this, a dialog opened from
/// a window (Assign Responder from Report Details, say) is pushed as a route
/// but can end up BEHIND the layer. Each time a dialog or bottom sheet is
/// pushed, the layer is moved directly beneath it, so the new dialog (and its
/// dark backdrop) is above all windows. Opening a window afterwards raises
/// the layer back to the top ([openFloatingWindow]), so whatever opened last
/// is always the one in front. Attach it with MaterialApp.navigatorObservers.
class FloatingWindowOrderObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is! RawDialogRoute && route is! ModalBottomSheetRoute) return;

    // The route's overlay entries are inserted after this callback, so move
    // the layer once they exist.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final layer = _layerEntry;
      final overlay = route.navigator?.overlay;

      if (layer == null || !layer.mounted || overlay == null) return;
      if (!route.isActive || route.overlayEntries.isEmpty) return;

      final first = route.overlayEntries.first;

      if (!first.mounted) return;

      overlay.rearrange([layer], below: first);
    });
  }
}

/// The single observer instance wired into MaterialApp (see main.dart).
final FloatingWindowOrderObserver floatingWindowOrderObserver =
    FloatingWindowOrderObserver();

/// Opens a floating window for [reportID], or brings the existing one of the
/// same [kind] to the front.
void openFloatingWindow(
  BuildContext context, {
  required FloatingWindowKind kind,
  required String reportID,
  required Widget child,
  required double width,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final entry = _layerEntry;

  if (entry == null || !entry.mounted) {
    final created = OverlayEntry(builder: (_) => const FloatingWindowLayer());
    _layerEntry = created;
    overlay.insert(created);
  } else {
    // Move the layer above anything pushed since it was inserted (e.g. the
    // full-screen map), so a new window is never hidden behind a modal.
    // rearrange keeps the entry's state, so open windows are untouched.
    overlay.rearrange([entry]);
  }

  ProviderScope.containerOf(context, listen: false)
      .read(floatingWindowsProvider.notifier)
      .open(
        kind: kind,
        reportID: reportID,
        child: child,
        screen: MediaQuery.sizeOf(context),
        width: width,
      );
}

/// Closes the floating window that contains [context]; inside a normal dialog
/// route it pops the route instead. Use it wherever a dialog that can be shown
/// either way closes itself.
void closeDialogOrWindow(BuildContext context) {
  final scope = FloatingWindowScope.maybeOf(context);

  if (scope != null) {
    scope.close();
  } else {
    Navigator.of(context).pop();
  }
}

class FloatingWindowScope extends InheritedWidget {
  const FloatingWindowScope({
    super.key,
    required this.isActive,
    required this.close,
    required this.moveBy,
    required super.child,
  });

  /// True for the window on top.
  final bool isActive;
  final VoidCallback close;
  final void Function(Offset delta) moveBy;

  static FloatingWindowScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FloatingWindowScope>();

  @override
  bool updateShouldNotify(FloatingWindowScope oldWidget) =>
      isActive != oldWidget.isActive;
}

class FloatingWindowLayer extends ConsumerWidget {
  const FloatingWindowLayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final windows = ref.watch(floatingWindowsProvider);

    // Only Positioned children and no background: empty areas do not absorb
    // pointer events, so the dashboard underneath stays clickable.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = 0; i < windows.length; i++)
          Positioned(
            key: ValueKey(windows[i].id),
            left: windows[i].offset.dx,
            top: windows[i].offset.dy,
            child: _WindowHost(
              window: windows[i],
              isActive: i == windows.length - 1,
            ),
          ),
      ],
    );
  }
}

class _WindowHost extends ConsumerWidget {
  const _WindowHost({required this.window, required this.isActive});

  final FloatingWindow window;
  final bool isActive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(floatingWindowsProvider.notifier);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => notifier.bringToFront(window.id),
      child: FloatingWindowScope(
        isActive: isActive,
        close: () => notifier.close(window.id),
        moveBy: (delta) =>
            notifier.moveBy(window.id, delta, MediaQuery.sizeOf(context)),
        child: window.child,
      ),
    );
  }
}
