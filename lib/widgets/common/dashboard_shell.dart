import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import '/widgets/common/brand_logo.dart';

/// One sidebar entry plus the page title/subtitle shown in the header while
/// it is selected.
class DashboardNavItem {
  final IconData icon;
  final String label;
  final String pageTitle;
  final String pageSubtitle;

  const DashboardNavItem({
    required this.icon,
    required this.label,
    required this.pageTitle,
    required this.pageSubtitle,
  });
}

// Hairlines and tile shades on the #3F4E4F chrome.
const _chromeLine = Color(0x1FFFFFFF); // white at 12%

const _kHeaderHeight = 68.0; // top bar and sidebar logo block share it
const _kSidebarWide = 214.0;
const _kSidebarCompact = 68.0;

/// Below this window width the sidebar collapses to an icon rail.
const _kCompactBreakpoint = 900.0;

/// The dashboard frame shared by the dispatcher and the Super Admin: logo,
/// sidebar navigation, page-title header and the content area. Each
/// dashboard only supplies its nav items, the selected index and the view.
class DashboardShell extends StatelessWidget {
  final List<DashboardNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  /// A divider is drawn above each of these item indices.
  final Set<int> dividersBefore;

  /// Unread/pending counts, keyed by item index.
  final Map<int, int> badgeCounts;

  /// Right side of the header (e.g. a [SessionChip]).
  final Widget? headerTrailing;

  /// Painted over everything (e.g. the notification banners).
  final Widget? overlay;

  /// The selected tab's view.
  final Widget child;

  const DashboardShell({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.child,
    this.dividersBefore = const {},
    this.badgeCounts = const {},
    this.headerTrailing,
    this.overlay,
  });

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < _kCompactBreakpoint;
    final index = selectedIndex.clamp(0, items.length - 1);

    return Scaffold(
      backgroundColor: AppColors.dashboardBackground,
      body: Stack(
        children: [
          Row(
            children: [
              _Sidebar(
                items: items,
                selectedIndex: index,
                onSelect: onSelect,
                dividersBefore: dividersBefore,
                badgeCounts: badgeCounts,
                compact: compact,
              ),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(
                      item: items[index],
                      selectedIndex: index,
                      trailing: headerTrailing,
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeIn,
                        switchOutCurve: Curves.easeOut,
                        // The default layout centers its children, which
                        // floated any tab shorter than the window into the
                        // middle of the screen. Pin every tab to the top-left
                        // and give it the full content area instead.
                        layoutBuilder: (current, previous) => Stack(
                          fit: StackFit.expand,
                          alignment: Alignment.topLeft,
                          children: [...previous, if (current != null) current],
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(index),
                          child: child,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (overlay != null) overlay!,
        ],
      ),
    );
  }
}

// ─── Sidebar ───────────────────────────────────────────────────────────────

class _Sidebar extends StatelessWidget {
  final List<DashboardNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Set<int> dividersBefore;
  final Map<int, int> badgeCounts;
  final bool compact;

  const _Sidebar({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.dividersBefore,
    required this.badgeCounts,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[];

    for (var i = 0; i < items.length; i++) {
      if (dividersBefore.contains(i)) {
        tiles.add(
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 6),
            child: Divider(color: _chromeLine, height: 1),
          ),
        );
      }

      tiles.add(
        _NavTile(
          item: items[i],
          isActive: selectedIndex == i,
          compact: compact,
          badgeCount: badgeCounts[i],
          onTap: () => onSelect(i),
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: compact ? _kSidebarCompact : _kSidebarWide,
      decoration: const BoxDecoration(
        color: AppColors.chrome,
        border: Border(right: BorderSide(color: _chromeLine)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Logo(compact: compact),
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 8 : 10,
                vertical: 12,
              ),
              children: tiles,
            ),
          ),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  final bool compact;

  const _Logo({required this.compact});

  @override
  Widget build(BuildContext context) {
    const mark = BrandLogo(size: 42, radius: 10);

    // Same height, fill and bottom hairline as _TopBar: one continuous band.
    const bandDecoration = BoxDecoration(
      color: AppColors.chrome,
      border: Border(bottom: BorderSide(color: _chromeLine)),
    );

    if (compact) {
      return Container(
        height: _kHeaderHeight,
        decoration: bandDecoration,
        alignment: Alignment.center,
        child: mark,
      );
    }

    return Container(
      height: _kHeaderHeight,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: bandDecoration,
      alignment: Alignment.center,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          mark,
          const SizedBox(width: 10),
          const Expanded(
            // Shrink-wrap and centre: a default Column fills the header's
            // height and pins the text to the top.
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Saup Angeles',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: 0.8,
                  ),
                ),
                Text(
                  'Emergency\nAccess System',
                  style: TextStyle(
                    fontSize: 9,
                    color: AppColors.onChromeMuted,
                    height: 1.5,
                    letterSpacing: 0.1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Header ────────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  final DashboardNavItem item;
  final int selectedIndex;
  final Widget? trailing;

  const _TopBar({
    required this.item,
    required this.selectedIndex,
    required this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: _kHeaderHeight,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      decoration: const BoxDecoration(
        color: AppColors.chrome,
        border: Border(bottom: BorderSide(color: _chromeLine)),
      ),
      child: Row(
        children: [
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: Align(
                key: ValueKey(selectedIndex),
                alignment: Alignment.centerLeft,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.pageTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: AppColors.onChrome,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      item.pageSubtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.onChromeMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 16), trailing!],
        ],
      ),
    );
  }
}

// ─── Nav tile ──────────────────────────────────────────────────────────────

class _NavTile extends StatefulWidget {
  final DashboardNavItem item;
  final bool isActive;
  final bool compact;
  final VoidCallback onTap;
  final int? badgeCount;

  const _NavTile({
    required this.item,
    required this.isActive,
    required this.compact,
    required this.onTap,
    this.badgeCount,
  });

  @override
  State<_NavTile> createState() => _NavTileState();
}

class _NavTileState extends State<_NavTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.isActive;
    final count = widget.badgeCount ?? 0;
    var bg = Colors.transparent;

    if (active) {
      bg = AppColors.navActive;
    } else if (_hovered) {
      bg = Colors.white.withValues(alpha: 0.06);
    }

    final icon = Icon(
      widget.item.icon,
      size: widget.compact ? 20 : 17,
      color: active ? Colors.white : AppColors.onChromeMuted,
    );

    final badge = count > 0
        ? Container(
            constraints: const BoxConstraints(minWidth: 18),
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: AppColors.urgent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              count > 99 ? '99+' : '$count',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          )
        : null;

    final Widget content = widget.compact
        ? Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                icon,
                if (badge != null) Positioned(left: 12, bottom: 8, child: badge),
              ],
            ),
          )
        : Row(
            children: [
              icon,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: active ? Colors.white : AppColors.onChromeMuted,
                  ),
                ),
              ),
              if (badge != null) ...[const SizedBox(width: 6), badge],
            ],
          );

    final tile = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Stack(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: widget.compact ? 44 : null,
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: widget.compact
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: content,
            ),
            // Active marker: a thin white bar on the left edge.
            if (active)
              Positioned(
                left: 0,
                top: 11,
                bottom: 11,
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    return widget.compact
        ? Tooltip(message: widget.item.label, child: tile)
        : tile;
  }
}
