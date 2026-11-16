// lib/widgets/common/auth_layout.dart
import 'package:flutter/material.dart';
import '/utils/app_colors.dart';
import '/widgets/common/brand_logo.dart';

/// The layout shared by all auth screens, styled like the dashboard.
///
/// Wide screens: a dark brand panel on the left (centred logo over a quiet,
/// static pattern)
/// and the form on the right, on the dashboard's light grey background, in a
/// white bordered card.
/// Narrow screens: just the logo, then the card.
class AuthLayout extends StatelessWidget {
  final Widget form;

  /// Optional widget shown in the brand panel above the footer (e.g. step
  /// indicators).
  final Widget? leftExtra;

  const AuthLayout({
    super.key,
    required this.form,
    this.leftExtra,
  });

  /// Below this width the brand panel is dropped.
  static const double _splitBreakpoint = 900;

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= _splitBreakpoint;

    return Scaffold(
      backgroundColor: AppColors.dashBg,
      body: isWide
          ? Row(
              children: [
                Expanded(flex: 5, child: _BrandPanel(extra: leftExtra)),
                Expanded(flex: 4, child: _FormPanel(form: form, showLogo: false)),
              ],
            )
          : _FormPanel(form: form, showLogo: true),
    );
  }
}

// ─── Right side: the form card ───────────────────────────────────────────────

class _FormPanel extends StatelessWidget {
  final Widget form;
  final bool showLogo;

  const _FormPanel({required this.form, required this.showLogo});

  @override
  Widget build(BuildContext context) {
    final isNarrow = MediaQuery.sizeOf(context).width < 480;

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: isNarrow ? 16 : 32,
          vertical: 32,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showLogo) ...[
                const _BrandLockup(onDark: false),
                const SizedBox(height: 24),
              ],
              Container(
                padding: EdgeInsets.all(isNarrow ? 24 : 32),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.04),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: form,
              ),
              const SizedBox(height: 20),
              const Text(
                'Authorized dispatcher access only.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: AppColors.text3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Left side: brand panel ──────────────────────────────────────────────────

class _BrandPanel extends StatelessWidget {
  final Widget? extra;

  const _BrandPanel({this.extra});

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [AppColors.primary, Color(0xFF2B1B14)],
          ),
        ),
        child: Stack(
          children: [
            // Soft brand-colored glow in the top-left corner.
            Positioned(
              top: -160,
              left: -160,
              child: Container(
                width: 520,
                height: 520,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      AppColors.brandWith(0.35),
                      AppColors.brandWith(0),
                    ],
                  ),
                ),
              ),
            ),
            // Fine grid, then concentric rings centred behind the logo.
            CustomPaint(
              painter: _GridPainter(),
              child: const SizedBox.expand(),
            ),
            CustomPaint(
              painter: _RingsPainter(),
              child: const SizedBox.expand(),
            ),

            // Centred brand block.
            Center(
              child: Padding(
                padding: const EdgeInsets.all(48),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _BrandMark(),
                    if (extra != null) ...[
                      const SizedBox(height: 32),
                      extra!,
                    ],
                  ],
                ),
              ),
            ),

            // Footer.
            Positioned(
              left: 0,
              right: 0,
              bottom: 32,
              child: Text(
                '© ${DateTime.now().year} Saup Angeles',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: Colors.white.withValues(alpha: 0.4),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Large stacked logo for the brand panel: mark, name, short accent line,
/// product name.
class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandLogo(
          size: 72,
          radius: 20,
          shadow: [
            BoxShadow(
              color: AppColors.brandWith(0.45),
              blurRadius: 32,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        const SizedBox(height: 22),
        const Text(
          'Saup Angeles',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: 36,
          height: 3,
          decoration: BoxDecoration(
            color: AppColors.brand,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Emergency Access System',
          style: TextStyle(
            fontSize: 13,
            letterSpacing: 0.4,
            color: Colors.white.withValues(alpha: 0.6),
          ),
        ),
      ],
    );
  }
}

/// Static concentric rings and a soft glow, centred on the panel.
class _RingsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final base = size.shortestSide;

    // Glow behind the logo.
    final glowRadius = base * 0.45;
    canvas.drawCircle(
      center,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [AppColors.brandWith(0.20), AppColors.brandWith(0)],
        ).createShader(Rect.fromCircle(center: center, radius: glowRadius)),
    );

    const radii = [0.24, 0.36, 0.50, 0.66, 0.84];
    const alphas = [0.07, 0.06, 0.05, 0.04, 0.03];
    for (var i = 0; i < radii.length; i++) {
      final accent = i == 1; // one ring picks up the brand colour
      canvas.drawCircle(
        center,
        base * radii[i],
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = accent ? 1.5 : 1
          ..color = accent
              ? AppColors.brandWith(0.22)
              : Colors.white.withValues(alpha: alphas[i]),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ─── Shared logo (same mark and name as the dashboard sidebar) ───────────────

class _BrandLockup extends StatelessWidget {
  final bool onDark;

  const _BrandLockup({required this.onDark});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const BrandLogo(size: 42, radius: 10),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Saup Angeles',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: onDark ? Colors.white : AppColors.text1,
                letterSpacing: 0.8,
              ),
            ),
            Text(
              'Emergency Access System',
              style: TextStyle(
                fontSize: 10.5,
                color: onDark
                    ? Colors.white.withValues(alpha: 0.6)
                    : AppColors.text2,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.04)
      ..strokeWidth = 1;
    const spacing = 48.0;
    for (double x = 0; x < size.width; x += spacing) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y < size.height; y += spacing) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}