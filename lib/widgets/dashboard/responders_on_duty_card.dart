import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/dashboard_home_providers.dart';
import '/utils/glass_theme.dart';
import '/utils/initials.dart';
import '/widgets/glass/glass_card.dart';
import '/widgets/glass/glass_pieces.dart';

/// Light glass card with the responders who are on duty right now (those on a
/// call first). The list is capped; "+N more" says how many are left out.
class RespondersOnDutyCard extends ConsumerWidget {
  const RespondersOnDutyCard({super.key, this.onOpenRoster});

  /// Called by the "Roster" link (the dashboard opens the Responders tab).
  final VoidCallback? onOpenRoster;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roster = ref.watch(rosterProvider);

    return GlassCard(
      strongFill: true,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Responders On Duty',
                      style: GlassText.sans(
                        size: 16,
                        weight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Station roster & quick status',
                      style: GlassText.sans(
                        size: 12,
                        color: GlassColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onOpenRoster != null)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: GlassLink(
                    label: 'Roster',
                    color: GlassColors.themeRed,
                    onPressed: onOpenRoster,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          if (roster == null)
            const _Note('Loading roster…')
          else if (roster.entries.isEmpty)
            const _Note('Nobody is on duty right now.')
          else ...[
            for (var i = 0; i < roster.entries.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              _RosterRow(entry: roster.entries[i]),
            ],
            if (roster.totalOnDuty > roster.entries.length) ...[
              const SizedBox(height: 12),
              Text(
                '+${roster.totalOnDuty - roster.entries.length} more on duty',
                style: GlassText.sans(
                  size: 11,
                  weight: FontWeight.w600,
                  color: GlassColors.textMuted,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Text(
        text,
        style: GlassText.sans(size: 12, color: GlassColors.textMuted),
      ),
    );
  }
}

class _RosterRow extends StatefulWidget {
  const _RosterRow({required this.entry});

  final RosterEntry entry;

  @override
  State<_RosterRow> createState() => _RosterRowState();
}

class _RosterRowState extends State<_RosterRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final avatar = _AvatarStyle.forId(entry.responderId);
    final status = _statusFor(entry.status);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _hovered ? GlassColors.page : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: avatar.background,
                shape: BoxShape.circle,
                border: Border.all(color: avatar.border),
              ),
              child: Text(
                initialsOf(entry.name),
                style: GlassText.mono(
                  size: 12,
                  weight: FontWeight.w700,
                  color: avatar.foreground,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassText.sans(
                      size: 12,
                      weight: FontWeight.w700,
                      height: 1.1,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    entry.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GlassText.sans(
                      size: 11,
                      color: GlassColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: status.dot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  status.label,
                  style: GlassText.sans(
                    size: 11,
                    weight: FontWeight.w600,
                    color: status.text,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static ({String label, Color dot, Color text}) _statusFor(
    RosterStatus status,
  ) {
    switch (status) {
      case RosterStatus.onCall:
        return (
          label: 'On Call',
          dot: GlassColors.themeRed,
          text: GlassColors.danger,
        );
      case RosterStatus.available:
        return (
          label: 'Available',
          dot: GlassColors.green,
          text: GlassColors.green,
        );
      case RosterStatus.standby:
        return (
          label: 'Standby',
          dot: GlassColors.onDarkMuted,
          text: GlassColors.textMuted,
        );
    }
  }
}

/// Avatar colours from the reference (dark, blue, purple, orange). Picked
/// from the responder's id so a person keeps the same colour as the list
/// re-sorts.
class _AvatarStyle {
  const _AvatarStyle(this.background, this.foreground, this.border);

  final Color background;
  final Color foreground;
  final Color border;

  static const _palette = [
    _AvatarStyle(GlassColors.textFull, GlassColors.onDarkFull, Colors.transparent),
    _AvatarStyle(GlassColors.lighterBlue, GlassColors.textFull, GlassColors.cardBorder),
    _AvatarStyle(GlassColors.purple, Colors.white, Colors.transparent),
    _AvatarStyle(GlassColors.lighterOrange, GlassColors.textFull, GlassColors.cardBorder),
  ];

  static _AvatarStyle forId(String id) {
    var sum = 0;

    for (final unit in id.codeUnits) {
      sum += unit;
    }

    return _palette[sum % _palette.length];
  }
}
