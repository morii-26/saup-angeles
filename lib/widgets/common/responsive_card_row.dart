import 'package:flutter/material.dart';

/// Lays [children] (summary cards) out in one equal-width row while they all
/// fit at [minCardWidth]; on a narrower window they wrap into as many equal
/// columns as fit, instead of overflowing or crushing the text.
class ResponsiveCardRow extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  final double minCardWidth;

  const ResponsiveCardRow({
    super.key,
    required this.children,
    this.gap = 16,
    this.minCardWidth = 190,
  });

  @override
  Widget build(BuildContext context) {
    final n = children.length;

    if (n == 0) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final fitsInOneRow = !width.isFinite ||
            n * minCardWidth + (n - 1) * gap <= width;

        if (fitsInOneRow) {
          // Stretch so every card in the row is as tall as the tallest one
          // (a card with a note line is taller than one without).
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < n; i++) ...[
                  Expanded(child: children[i]),
                  if (i < n - 1) SizedBox(width: gap),
                ],
              ],
            ),
          );
        }

        final columns =
            ((width + gap) / (minCardWidth + gap)).floor().clamp(1, n);
        final cardWidth = (width - (columns - 1) * gap) / columns;

        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final c in children) SizedBox(width: cardWidth, child: c),
          ],
        );
      },
    );
  }
}
