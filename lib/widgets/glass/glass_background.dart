import 'package:flutter/material.dart';

import '/utils/app_colors.dart';

/// The page background of the glass dashboard: the flat dashboard colour
/// ([AppColors.dashboardBackground], #DCD7C9).
///
/// To use a picture instead, add it to the project (e.g.
/// `assets/images/dashboard_bg.jpg`, declared in pubspec) and pass
/// `image: const AssetImage('assets/images/dashboard_bg.jpg')`.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child, this.image});

  final Widget child;
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: AppColors.dashboardBackground),
        if (image != null)
          Positioned.fill(
            child: Image(
              image: image!,
              fit: BoxFit.cover,
              alignment: Alignment.center,
              // The photo is decorative: a missing asset must not break the
              // dashboard, the flat colour simply shows through instead.
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
        child,
      ],
    );
  }
}
