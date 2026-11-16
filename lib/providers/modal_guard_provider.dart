import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// How many dialogs / bottom sheets are currently open on the app's root
/// navigator. Maintained by [ModalGuardObserver]; read it through
/// [isModalOpenProvider].
class ModalDepthNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void change(int delta) {
    final next = state + delta;

    // Never negative, so one missed notification can't wedge the guard.
    state = next < 0 ? 0 : next;
  }
}

final modalDepthProvider =
    NotifierProvider<ModalDepthNotifier, int>(ModalDepthNotifier.new);

/// True while ANY dialog or bottom sheet is open over the dashboard.
///
/// Background Google Maps watch this and turn their gestures off, so a map
/// can't be dragged or zoomed (or a pin tapped) behind a modal. Maps that
/// live INSIDE a dialog (responder tracking, the station location picker)
/// must not watch it, or they would lock themselves.
final isModalOpenProvider = Provider<bool>(
  (ref) => ref.watch(modalDepthProvider) > 0,
);

/// Counts modal routes as they open and close on the navigator it is
/// attached to (MaterialApp.navigatorObservers).
///
/// Only dialogs ([RawDialogRoute]: showDialog, showGeneralDialog, pickers)
/// and bottom sheets count. Dropdown and popup menus are deliberately
/// ignored: they are not modals over the dashboard.
class ModalGuardObserver extends NavigatorObserver {
  ModalGuardObserver(this._onChange);

  final void Function(int delta) _onChange;

  static bool _isModal(Route<dynamic>? route) =>
      route is RawDialogRoute || route is ModalBottomSheetRoute;

  // Navigator callbacks can fire while the framework is building or
  // laying out, where a provider must not be modified: defer to a microtask.
  void _notify(int delta) {
    if (delta == 0) return;

    scheduleMicrotask(() => _onChange(delta));
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _notify(_isModal(route) ? 1 : 0);

  // Fires when the pop STARTS, so gestures come back as the dialog fades out.
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _notify(_isModal(route) ? -1 : 0);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _notify(_isModal(route) ? -1 : 0);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _notify((_isModal(newRoute) ? 1 : 0) - (_isModal(oldRoute) ? 1 : 0));
}

/// The observer wired into MaterialApp (see main.dart).
final modalGuardObserverProvider = Provider<ModalGuardObserver>(
  (ref) => ModalGuardObserver(
    (delta) => ref.read(modalDepthProvider.notifier).change(delta),
  ),
);
