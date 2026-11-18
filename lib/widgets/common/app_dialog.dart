import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The barrier behind every dialog: a SOLID 50% black scrim.
///
/// It must be non-transparent, not just for looks. On Flutter web the Google
/// Map is an HTML platform view, and a fully transparent barrier paints
/// nothing, so pointer events fall straight through it to the map (pins,
/// drags, scroll-zoom) behind the dialog. A painted scrim covers the whole
/// viewport and swallows them.
final Color kDialogBarrierColor = Colors.black.withValues(alpha: 0.5);

/// `showDialog` with the app's modal rules applied, so the dashboard behind a
/// dialog can never be interacted with:
///  - the barrier covers the whole viewport and is never transparent (a
///    missing, or fully transparent, [barrierColor] becomes
///    [kDialogBarrierColor]);
///  - [barrierDismissible] stays a per-dialog decision. It defaults to true;
///    forms and in-flight actions pass false.
///
/// Every dialog in the app goes through this function. Opening one also
/// registers with the ModalGuardObserver (providers/modal_guard_provider.dart),
/// which is what switches the background maps' gestures off.
///
/// Every dialog is also MOVABLE: the builder's result is wrapped in a
/// [DialogDragHost], and [AppDialogShell]'s header is the drag handle (grab
/// the title bar and move it, like a desktop window). Dialogs are routes on
/// the root navigator, so each new dialog opens in FRONT of the one that
/// opened it and closing it returns to the one behind. Full-screen dialogs
/// simply have no handle and stay put.
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
}) {
  final scrim = (barrierColor == null || barrierColor.a == 0)
      ? kDialogBarrierColor
      : barrierColor;

  return showDialog<T>(
    context: context,
    builder: (dialogContext) => DialogDragHost(child: builder(dialogContext)),
    barrierDismissible: barrierDismissible,
    barrierColor: scrim,
    barrierLabel: barrierLabel,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
  );
}


// ─────────────────────────────────────────────────────────────────────────────
// Moving a dialog
// ─────────────────────────────────────────────────────────────────────────────

/// How much of a dragged dialog must stay on screen, so its header can never
/// be lost off an edge.
const double _kKeepVisibleX = 140;
const double _kKeepVisibleY = 56;

/// Lets a dialog's header move the dialog. Provided by [DialogDragHost];
/// read with [DialogDragScope.maybeOf] (null for a floating window or a
/// dialog that was not opened through [showAppDialog]).
class DialogDragScope extends InheritedWidget {
  const DialogDragScope({
    super.key,
    required this.move,
    required super.child,
  });

  /// Moves the dialog by [delta]. [dialogSize] is the dialog's own size,
  /// used to keep its header on screen.
  final void Function(Offset delta, Size dialogSize) move;

  static DialogDragScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DialogDragScope>();

  @override
  bool updateShouldNotify(DialogDragScope oldWidget) => false;
}

/// Holds a dialog's position and shifts the whole dialog by it. The offset is
/// measured from where the dialog opens (the centre of the window), so a new
/// dialog always starts centred, in front of the one behind it.
class DialogDragHost extends StatefulWidget {
  const DialogDragHost({super.key, required this.child});

  final Widget child;

  @override
  State<DialogDragHost> createState() => _DialogDragHostState();
}

class _DialogDragHostState extends State<DialogDragHost> {
  Offset _offset = Offset.zero;

  void _move(Offset delta, Size dialog) {
    final screen = MediaQuery.sizeOf(context);

    // Where the dialog sits when the offset is zero (centred).
    final restLeft = (screen.width - dialog.width) / 2;
    final restTop = (screen.height - dialog.height) / 2;

    final minDx = _kKeepVisibleX - dialog.width - restLeft;
    final maxDx = math.max(minDx, screen.width - _kKeepVisibleX - restLeft);
    final minDy = -restTop;
    final maxDy = math.max(minDy, screen.height - _kKeepVisibleY - restTop);

    final next = Offset(
      (_offset.dx + delta.dx).clamp(minDx, maxDx).toDouble(),
      (_offset.dy + delta.dy).clamp(minDy, maxDy).toDouble(),
    );

    if (next != _offset) setState(() => _offset = next);
  }

  @override
  Widget build(BuildContext context) {
    // Always a Transform (even at zero) so the child's state is never
    // rebuilt when the dialog is first moved.
    return Transform.translate(
      offset: _offset,
      child: DialogDragScope(move: _move, child: widget.child),
    );
  }
}
