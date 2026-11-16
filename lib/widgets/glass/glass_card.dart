import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '/utils/glass_theme.dart';

/// Which of the reference's two card surfaces to draw.
enum GlassTone {
  /// White at 65-68% over the page, white border (KPI, table, roster, stats).
  light,

  /// Navy at 80% over the page, faint white border (map, dispatch queue).
  dark,
}

/// A frosted-glass card: translucent fill + backdrop blur + hairline border +
/// soft shadow, clipped to [radius].
///
/// The shadow is drawn OUTSIDE the clip (a clipped shadow would vanish) and
/// the blur INSIDE it, so the blur never bleeds past the rounded corners.
///
/// [backdrop] children are painted behind [child] inside the clip; the dark
/// cards use it for their coloured corner glows.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.tone = GlassTone.light,
    this.padding = EdgeInsets.zero,
    this.radius = 16,
    this.blur,
    this.shadow,
    this.strongFill = false,
    this.frosted = true,
    this.backdrop = const [],
  });

  final Widget child;
  final GlassTone tone;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// Gaussian sigma of the backdrop blur (CSS `blur(Npx)` is the same unit).
  /// Defaults to 16 for light cards and 20 for dark ones, as in the reference.
  final double? blur;

  /// Overrides the tone's default shadow.
  final List<BoxShadow>? shadow;

  /// Light tone only: the 68% fill of the content cards instead of the 65%
  /// of the KPI cards.
  final bool strongFill;

  /// False skips the backdrop blur and just draws the tinted fill. Use it for
  /// a card that wraps a platform view (the Google map on web), which must
  /// not sit under a BackdropFilter.
  final bool frosted;

  final List<Widget> backdrop;

  @override
  Widget build(BuildContext context) {
    final dark = tone == GlassTone.dark;
    final shape = BorderRadius.circular(radius);
    final sigma = blur ?? (dark ? 20.0 : 16.0);

    final fill = dark
        ? GlassColors.darkCardFill
        : (strongFill
            ? GlassColors.lightCardFillStrong
            : GlassColors.lightCardFill);

    final surface = DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: shape,
        border: Border.all(
          color:
              dark ? GlassColors.darkCardBorder : GlassColors.lightCardBorder,
        ),
      ),
      // passthrough: when the card is stretched (equal-height KPI row) its
      // content gets the same tight size, so it can pin things to the bottom.
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          ...backdrop,
          Padding(padding: padding, child: child),
        ],
      ),
    );

    return CustomPaint(
      // Painted before the child, and only OUTSIDE the card's outline (see
      // _OuterShadowPainter): CSS clips box-shadow to the outside of the box,
      // Flutter does not, so a plain BoxShadow would darken the glass.
      painter: _OuterShadowPainter(
        radius: shape,
        shadows: shadow ?? (dark ? GlassShadows.dark : GlassShadows.light),
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: frosted
            ? BackdropFilter(
                filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
                child: surface,
              )
            : surface,
      ),
    );
  }
}

/// Draws [shadows] around a rounded rectangle but never underneath it, like
/// CSS `box-shadow`.
class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter({required this.radius, required this.shadows});

  final BorderRadius radius;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    if (shadows.isEmpty || size.isEmpty) return;

    final box = Offset.zero & size;
    final outline = radius.toRRect(box);

    // Everything except the card's own outline.
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(box.inflate(160)),
      Path()..addRRect(outline),
    );

    canvas.save();
    canvas.clipPath(outside);

    for (final shadow in shadows) {
      canvas.drawRRect(
        outline.shift(shadow.offset).inflate(shadow.spreadRadius),
        shadow.toPaint(),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter old) =>
      old.radius != radius || old.shadows != shadows;
}

/// A soft coloured glow for a dark card's corner (the reference's blurred,
/// gradient circles). A radial gradient, not a real blur: same look, far
/// cheaper to paint.
class GlassGlow extends StatelessWidget {
  const GlassGlow({
    super.key,
    required this.color,
    this.size = 320,
    this.top,
    this.left,
    this.right,
    this.bottom,
  });

  final Color color;
  final double size;
  final double? top;
  final double? left;
  final double? right;
  final double? bottom;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top,
      left: left,
      right: right,
      bottom: bottom,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
          ),
        ),
      ),
    );
  }
}
