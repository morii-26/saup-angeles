import 'package:flutter/material.dart';

import '/utils/app_colors.dart';

/// The Saup Angeles app icon (assets/images/logo.png). The image already
/// carries its own rounded orange tile, so it is only clipped to [radius],
/// never placed on a second coloured container. One widget so the dashboard
/// sidebar and the sign-in screens always show the same mark.
///
/// If the asset cannot be loaded the previous icon tile is drawn instead, so
/// a missing file never breaks the layout.
class BrandLogo extends StatelessWidget {
  final double size;
  final double radius;
  final List<BoxShadow>? shadow;

  const BrandLogo({
    super.key,
    this.size = 42,
    this.radius = 10,
    this.shadow,
  });

  @override
  Widget build(BuildContext context) {
    final shape = BorderRadius.circular(radius);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(borderRadius: shape, boxShadow: shadow),
      child: ClipRRect(
        borderRadius: shape,
        child: Image.asset(
          'assets/images/logo.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          semanticLabel: 'Saup Angeles logo',
          errorBuilder: (_, _, _) => Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            color: AppColors.brand,
            child: Icon(
              Icons.medical_services_rounded,
              color: Colors.white,
              size: size * 0.5,
            ),
          ),
        ),
      ),
    );
  }
}
