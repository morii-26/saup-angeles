import 'package:flutter/material.dart';

import '/utils/glass_theme.dart';

/// A small status dot. With [ping] it radiates a fading ring (Tailwind
/// `animate-ping`); with [pulse] it breathes (`animate-pulse`). Both stop for
/// people who asked the system to reduce motion.
class PulseDot extends StatefulWidget {
  const PulseDot({
    super.key,
    required this.color,
    this.size = 8,
    this.ping = false,
    this.pulse = false,
    this.glow = true,
    this.ringColor,
  });

  final Color color;
  final double size;
  final bool ping;
  final bool pulse;
  final bool glow;

  /// Colour of the expanding ring (defaults to [color]).
  final Color? ringColor;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  bool get _animated => widget.ping || widget.pulse;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    if (!_animated || reduceMotion) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(PulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!_animated) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating &&
        !MediaQuery.disableAnimationsOf(context)) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _dot(Color color, {bool glow = false}) {
    return Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        boxShadow: glow
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.8),
                  blurRadius: widget.size,
                ),
              ]
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final core = widget.pulse
        ? AnimatedBuilder(
            animation: _controller,
            builder: (_, child) {
              // 1 -> .5 -> 1, like animate-pulse.
              final t = (_controller.value * 2 - 1).abs();
              return Opacity(opacity: 0.5 + 0.5 * t, child: child);
            },
            child: _dot(widget.color, glow: widget.glow),
          )
        : _dot(widget.color, glow: widget.glow);

    if (!widget.ping) {
      return SizedBox(width: widget.size, height: widget.size, child: core);
    }

    final ring = widget.ringColor ?? widget.color;

    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _controller,
            builder: (_, _) {
              // Tailwind ping: grows to 2x and fades out by 75% of the loop.
              final t = Curves.easeOut.transform(
                (_controller.value / 0.75).clamp(0.0, 1.0),
              );
              return Opacity(
                opacity: 0.75 * (1 - t),
                child: Transform.scale(scale: 1 + t, child: _dot(ring)),
              );
            },
          ),
          core,
        ],
      ),
    );
  }
}

/// A rounded "pill" badge (e.g. "4 Recorded", "Live", status chips).
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.label,
    required this.foreground,
    required this.background,
    required this.border,
    this.mono = true,
    this.size = 11,
    this.weight = FontWeight.w700,
    this.leading,
    this.radius = 999,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    this.letterSpacing,
  });

  final String label;
  final Color foreground;
  final Color background;
  final Color border;
  final bool mono;
  final double size;
  final FontWeight weight;
  final Widget? leading;
  final double radius;
  final EdgeInsetsGeometry padding;
  final double? letterSpacing;

  @override
  Widget build(BuildContext context) {
    final style = mono
        ? GlassText.mono(
            size: size,
            weight: weight,
            color: foreground,
            letterSpacing: letterSpacing,
          )
        : GlassText.sans(
            size: size,
            weight: weight,
            color: foreground,
            letterSpacing: letterSpacing,
          );

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 5)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
          ),
        ],
      ),
    );
  }
}

/// A small text link such as "View All" / "Roster". [onPressed] null renders
/// nothing clickable (but keeps the layout).
class GlassLink extends StatefulWidget {
  const GlassLink({
    super.key,
    required this.label,
    required this.color,
    this.onPressed,
    this.trailing,
  });

  final String label;
  final Color color;
  final VoidCallback? onPressed;
  final Widget? trailing;

  @override
  State<GlassLink> createState() => _GlassLinkState();
}

class _GlassLinkState extends State<GlassLink> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onPressed == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPressed,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.label,
              style: GlassText.sans(
                size: 12,
                weight: FontWeight.w700,
                color: widget.color,
              ).copyWith(
                decoration:
                    _hovered ? TextDecoration.underline : TextDecoration.none,
                decorationColor: widget.color,
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: 4),
              widget.trailing!,
            ],
          ],
        ),
      ),
    );
  }
}
