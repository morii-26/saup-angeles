import 'package:flutter/material.dart';

import '/utils/glass_theme.dart';

/// A filter dropdown in the glass style: frosted white pill, hairline border
/// that turns red on hover/focus, chevron icon, rounded translucent menu.
///
/// Same shape as the old private `_FilterDropdown` (value / hint / items /
/// onChanged), so it replaces a bare [DropdownButton] one-for-one. Leave
/// [width] null to size to the content.
class GlassDropdown<T> extends StatefulWidget {
  const GlassDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint = '',
    this.width,
    this.height = 40,
    this.prefixIcon,
  });

  final T value;
  final String hint;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?>? onChanged;
  final double? width;
  final double height;

  /// Small icon before the value (e.g. Icons.flag_outlined for "Priority").
  final IconData? prefixIcon;

  @override
  State<GlassDropdown<T>> createState() => _GlassDropdownState<T>();
}

class _GlassDropdownState<T> extends State<GlassDropdown<T>> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    final active = enabled && (_hovered || _focused);

    final field = AnimatedContainer(
      duration: const Duration(milliseconds: 140),
      height: widget.height,
      width: widget.width,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: active ? 0.95 : 0.7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _focused
              ? GlassColors.themeRed
              : (active ? GlassColors.redTint : GlassColors.cardBorder),
          width: _focused ? 1.5 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: widget.width == null ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (widget.prefixIcon != null) ...[
            Icon(widget.prefixIcon, size: 16, color: GlassColors.textMuted),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: widget.value,
                isDense: true,
                isExpanded: widget.width != null,
                hint: Text(
                  widget.hint,
                  style: GlassText.sans(
                    size: 13,
                    weight: FontWeight.w500,
                    color: GlassColors.textMuted,
                  ),
                ),
                items: widget.items,
                onChanged: widget.onChanged,
                focusColor: Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                dropdownColor: Colors.white.withValues(alpha: 0.97),
                elevation: 8,
                menuMaxHeight: 360,
                icon: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 20,
                  color: enabled
                      ? GlassColors.textMuted
                      : GlassColors.textMuted.withValues(alpha: 0.4),
                ),
                style: GlassText.sans(size: 13, weight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );

    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: field,
      ),
    );
  }
}
