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
    builder: builder,
    barrierDismissible: barrierDismissible,
    barrierColor: scrim,
    barrierLabel: barrierLabel,
    useSafeArea: useSafeArea,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
  );
}
