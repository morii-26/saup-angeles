import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart' show User;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_provider.dart';

/// What a floating window shows. One window per (kind, reportID): opening the
/// same one again just brings it to the front.
enum FloatingWindowKind { reportDetail, responderTracking }

/// A non-modal, draggable window living above the dashboard.
@immutable
class FloatingWindow {
  const FloatingWindow({
    required this.id,
    required this.kind,
    required this.reportID,
    required this.offset,
    required this.width,
    required this.child,
  });

  final int id;
  final FloatingWindowKind kind;
  final String reportID;

  /// Top-left corner, in overlay (window) coordinates.
  final Offset offset;

  /// Used only to keep the window's header reachable while dragging.
  final double width;

  /// Built once when the window opens and reused on every move, so dragging
  /// repositions the window without rebuilding its content.
  final Widget child;

  FloatingWindow copyWith({Offset? offset}) => FloatingWindow(
        id: id,
        kind: kind,
        reportID: reportID,
        offset: offset ?? this.offset,
        width: width,
        child: child,
      );
}

/// The open floating windows, back to front: the LAST one is on top.
class FloatingWindowsNotifier extends Notifier<List<FloatingWindow>> {
  int _nextId = 1;

  /// How much of a window's header must stay on screen while dragging.
  static const double _keepVisibleX = 140;
  static const double _keepVisibleY = 56;

  @override
  List<FloatingWindow> build() {
    // Never carry a window over to the next account.
    ref.listen<AsyncValue<User?>>(authStateChangesProvider, (_, next) {
      if (next.hasValue && next.value == null) closeAll();
    });

    return const [];
  }

  /// Opens a window, or focuses the existing one for the same report.
  int open({
    required FloatingWindowKind kind,
    required String reportID,
    required Widget child,
    required Size screen,
    required double width,
  }) {
    for (final w in state) {
      if (w.kind == kind && w.reportID == reportID) {
        bringToFront(w.id);
        return w.id;
      }
    }

    // Stagger new windows around the centre so they never hide each other.
    final step = (state.length % 5) - 2;
    final x = math.max(0.0, (screen.width - width) / 2 + step * 32);
    final y = 24.0 + (state.length % 5) * 32;

    final id = _nextId++;
    state = [
      ...state,
      FloatingWindow(
        id: id,
        kind: kind,
        reportID: reportID,
        offset: Offset(x, y),
        width: width,
        child: child,
      ),
    ];

    return id;
  }

  void bringToFront(int id) {
    final index = state.indexWhere((w) => w.id == id);
    if (index < 0 || index == state.length - 1) return;

    final window = state[index];
    state = [
      for (final w in state)
        if (w.id != id) w,
      window,
    ];
  }

  void moveBy(int id, Offset delta, Size screen) {
    state = [
      for (final w in state)
        if (w.id == id)
          w.copyWith(
            offset: Offset(
              (w.offset.dx + delta.dx).clamp(
                _keepVisibleX - w.width,
                math.max(_keepVisibleX - w.width, screen.width - _keepVisibleX),
              ),
              (w.offset.dy + delta.dy).clamp(
                0.0,
                math.max(0.0, screen.height - _keepVisibleY),
              ),
            ),
          )
        else
          w,
    ];
  }

  void close(int id) {
    if (!state.any((w) => w.id == id)) return;
    state = [
      for (final w in state)
        if (w.id != id) w,
    ];
  }

  void closeAll() {
    if (state.isNotEmpty) state = const [];
  }
}

final floatingWindowsProvider =
    NotifierProvider<FloatingWindowsNotifier, List<FloatingWindow>>(
  FloatingWindowsNotifier.new,
);
