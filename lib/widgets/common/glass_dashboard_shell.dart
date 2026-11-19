import 'package:flutter/material.dart';

import '/utils/app_colors.dart';
import '/utils/glass_dashboard_theme.dart';
import '/utils/glass_theme.dart';
import '/widgets/common/dashboard_shell.dart' show DashboardNavItem;
import '/widgets/common/brand_logo.dart';
import '/widgets/glass/glass_background.dart';
import '/widgets/glass/glass_pieces.dart';

const _kSidebarWide = 256.0;
const _kSidebarCompact = 76.0;

/// Height of the top bar AND of the sidebar's logo block, so the two form
/// one continuous band across the top of the dashboard.
double _headerHeight(bool compact) => compact ? 68.0 : 80.0;

/// Below this window width the sidebar collapses to an icon rail.
const _kCompactBreakpoint = 900.0;

/// The Dispatcher Dashboard's frame: logo, sidebar navigation, page-title
/// header and the content area, in the frosted-glass style over
/// [GlassBackground].
///
/// The Super Admin dashboard keeps using the original [DashboardShell]. This
/// one also wraps the tab area in [glassThemeData], which is what restyles the
/// buttons, inputs, menus and cards of every Dispatcher tab (and of the
/// dialogs they open) without touching those widgets' Super Admin look.
class GlassDashboardShell extends StatelessWidget {
  final List<DashboardNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  /// A divider is drawn above each of these item indices.
  final Set<int> dividersBefore;

  /// A small caps group label drawn above these item indices (below the
  /// divider, if there is one), e.g. {0: 'Operations', 4: 'Administration'}.
  /// Hidden while the sidebar is collapsed to icons.
  final Map<int, String> sectionLabels;

  /// Unread/pending counts, keyed by item index.
  final Map<int, int> badgeCounts;

  /// Right side of the header (e.g. a [SessionChip]).
  final Widget? headerTrailing;

  /// Optional box pinned to the bottom of the sidebar (e.g. station status).
  /// Nothing is drawn when null.
  final Widget? sidebarFooter;

  /// Painted over everything (e.g. the notification banners).
  final Widget? overlay;

  /// Page background picture. Null draws the built-in gradient wash.
  final ImageProvider? background;

  /// The selected tab's view.
  final Widget child;

  /// Fill of the sidebar (logo block included) and of the top bar. The
  /// Dispatcher Dashboard passes the dispatcher's department shade (see
  /// DepartmentChrome); both use the same value so they read as one band.
  final Color chromeColor;

  const GlassDashboardShell({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.child,
    this.dividersBefore = const {},
    this.sectionLabels = const {},
    this.badgeCounts = const {},
    this.headerTrailing,
    this.sidebarFooter,
    this.overlay,
    this.background,
    this.chromeColor = AppColors.chrome,
  });

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < _kCompactBreakpoint;
    final index = selectedIndex.clamp(0, items.length - 1);

    // The chips supplied by the caller (clock, bell, profile) use the default
    // text style; give them the dashboard's font like the rest of the chrome.
    final base = Theme.of(context);
    final trailing = headerTrailing == null
        ? null
        : Theme(
            data: base.copyWith(
              textTheme: base.textTheme.apply(fontFamily: GlassFonts.sans),
            ),
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontFamily: GlassFonts.sans),
              child: headerTrailing!,
            ),
          );

    return Scaffold(
      backgroundColor: AppColors.dashboardBackground,
      body: GlassBackground(
        image: background,
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Sidebar(
                  items: items,
                  selectedIndex: index,
                  onSelect: onSelect,
                  dividersBefore: dividersBefore,
                  sectionLabels: sectionLabels,
                  badgeCounts: badgeCounts,
                  compact: compact,
                  footer: sidebarFooter,
                  chrome: chromeColor,
                ),
                Expanded(
                  child: Column(
                    children: [
                      _TopBar(
                        item: items[index],
                        selectedIndex: index,
                        compact: compact,
                        trailing: trailing,
                        chrome: chromeColor,
                      ),
                      Expanded(
                        child: Theme(
                          data: glassThemeData(base),
                          child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          switchInCurve: Curves.easeIn,
                          switchOutCurve: Curves.easeOut,
                          // The default layout centers its children, which
                          // floated any tab shorter than the window into the
                          // middle of the screen. Pin every tab to the
                          // top-left and give it the full content area.
                          layoutBuilder: (current, previous) => Stack(
                            fit: StackFit.expand,
                            alignment: Alignment.topLeft,
                            children: [
                              ...previous,
                              if (current != null) current,
                            ],
                          ),
                          child: KeyedSubtree(
                            key: ValueKey(index),
                            child: child,
                          ),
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
      ),
    );
  }
}

// ─── Sidebar ───────────────────────────────────────────────────────────────

// Hairlines and tile shades, drawn over the department chrome colour.
const _sidebarLine = Color(0x1FFFFFFF); // white at 12%
const _tileShade = Color(0x2E000000); // black at 18%
const _tileShadeHover = Color(0x42000000); // black at 26%

class _Sidebar extends StatelessWidget {
  final List<DashboardNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Set<int> dividersBefore;
  final Map<int, String> sectionLabels;
  final Map<int, int> badgeCounts;
  final bool compact;
  final Widget? footer;
  final Color chrome;

  const _Sidebar({
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.dividersBefore,
    required this.sectionLabels,
    required this.badgeCounts,
    required this.compact,
    required this.footer,
    required this.chrome,
  });

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[];

    for (var i = 0; i < items.length; i++) {
      if (dividersBefore.contains(i)) {
        tiles.add(
          const Padding(
            padding: EdgeInsets.only(top: 14, bottom: 4),
            child: Divider(color: _sidebarLine, height: 1),
          ),
        );
      }

      final label = sectionLabels[i];

      if (label != null && !compact) {
        tiles.add(_SectionLabel(label));
      }

      tiles.add(
        _NavTile(
          item: items[i],
          isActive: selectedIndex == i,
          compact: compact,
          badgeCount: badgeCounts[i],
          chrome: chrome,
          onTap: () => onSelect(i),
        ),
      );
    }

    return ClipRect(
      child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: compact ? _kSidebarCompact : _kSidebarWide,
          decoration: BoxDecoration(
            color: chrome,
            border: const Border(right: BorderSide(color: _sidebarLine)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Brand(compact: compact, chrome: chrome),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 14,
                    vertical: 14,
                  ),
                  children: tiles,
                ),
              ),
              if (footer != null && !compact)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _tileShade,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _sidebarLine),
                  ),
                  child: footer,
                ),
            ],
          ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Text(
        text.toUpperCase(),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GlassText.mono(
          size: 10,
          weight: FontWeight.w600,
          color: AppColors.onChromeMuted,
          letterSpacing: 1.5,
        ),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand({required this.compact, required this.chrome});

  final bool compact;
  final Color chrome;

  @override
  Widget build(BuildContext context) {
    // Red gradient ring round the app icon, like the reference's emblem.
    final emblem = Container(
      width: 40,
      height: 40,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [GlassColors.themeRed, GlassColors.danger],
        ),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: GlassColors.themeRed.withValues(alpha: 0.3),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: const BrandLogo(size: 36, radius: 10),
    );

    // Same height, fill and bottom hairline as _TopBar, so the sidebar logo
    // and the header read as one band with no step or colour change.
    return Container(
      width: double.infinity,
      height: _headerHeight(compact),
      padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 20),
      decoration: BoxDecoration(
        color: chrome,
        border: const Border(bottom: BorderSide(color: _sidebarLine)),
      ),
      alignment: Alignment.center,
      child: compact
          ? Center(child: emblem)
          : Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                emblem,
                const SizedBox(width: 14),
                Expanded(
                  // A Column is as tall as its parent by default, which left
                  // the text stuck to the top of the header while the emblem
                  // was centred. Shrink-wrap it and centre it instead.
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Saup Angeles',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GlassText.sans(
                                size: 16,
                                weight: FontWeight.w700,
                                color: GlassColors.onDarkFull,
                                letterSpacing: -0.3,
                                height: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          const PulseDot(
                            color: GlassColors.green,
                            size: 8,
                            pulse: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'EMERGENCY ACCESS SYSTEM',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: GlassText.mono(
                          size: 11,
                          weight: FontWeight.w500,
                          color: AppColors.onChromeMuted,
                          height: 1.25,
                          letterSpacing: 0.6,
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
  final bool compact;
  final Widget? trailing;
  final Color chrome;

  const _TopBar({
    required this.item,
    required this.selectedIndex,
    required this.compact,
    required this.trailing,
    required this.chrome,
  });

  @override
  Widget build(BuildContext context) {
    final trailingWidget = trailing;

    return ClipRect(
      child: Container(
          height: _headerHeight(compact),
          padding: EdgeInsets.symmetric(horizontal: compact ? 20 : 32),
          decoration: BoxDecoration(
            color: chrome,
            border: const Border(bottom: BorderSide(color: _sidebarLine)),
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
                          style: GlassText.sans(
                            size: compact ? 17 : 20,
                            weight: FontWeight.w800,
                            color: GlassColors.onDarkFull,
                            letterSpacing: -0.5,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.pageSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GlassText.sans(
                            size: 12,
                            weight: FontWeight.w500,
                            color: AppColors.onChromeMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (trailingWidget != null) ...[
                const SizedBox(width: 16),
                trailingWidget,
              ],
            ],
          ),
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
  final Color chrome;

  const _NavTile({
    required this.item,
    required this.isActive,
    required this.compact,
    required this.onTap,
    required this.chrome,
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
    final radius = BorderRadius.circular(12);

    final icon = Icon(
      widget.item.icon,
      size: widget.compact ? 20 : 17,
      color: active ? widget.chrome : AppColors.onChromeMuted,
    );

    // Count chip (Live Incidents): red-tinted, mono, like the reference.
    final Widget? badge = count > 0
        ? Container(
            constraints: const BoxConstraints(minWidth: 22),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: GlassColors.lighterRed,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: GlassColors.redTint),
            ),
            child: Text(
              count > 99 ? '99+' : '$count',
              textAlign: TextAlign.center,
              style: GlassText.mono(
                size: 11,
                weight: FontWeight.w700,
                color: GlassColors.danger,
                height: 1.2,
              ),
            ),
          )
        : null;

    // The active tile shows a live "ping" dot unless it carries a count.
    final Widget? trailing = badge ??
        (active
            ? PulseDot(
                color: widget.chrome,
                ringColor: widget.chrome.withValues(alpha: 0.6),
                size: 10,
                ping: true,
              )
            : null);

    final Widget content = widget.compact
        ? Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                icon,
                if (badge != null)
                  Positioned(left: 12, bottom: 8, child: badge),
              ],
            ),
          )
        : Row(
            children: [
              icon,
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GlassText.sans(
                    size: 14,
                    weight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active ? widget.chrome : AppColors.onChromeMuted,
                    letterSpacing: active ? 0.2 : 0,
                  ),
                ),
              ),
              if (trailing != null) ...[const SizedBox(width: 6), trailing],
            ],
          );

    final BoxDecoration decoration;

    if (active) {
      decoration = BoxDecoration(
        // Solid white; the icon, label and marker carry the department's
        // dark colour on top of it.
        color: Colors.white,
        borderRadius: radius,
        border: Border.all(color: Colors.white),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 15,
            spreadRadius: -3,
            offset: const Offset(0, 10),
          ),
        ],
      );
    } else {
      decoration = BoxDecoration(
        // Slightly darker than the sidebar, like the reference's tiles.
        color: _hovered ? _tileShadeHover : _tileShade,
        borderRadius: radius,
        border: Border.all(
          color: _hovered ? Colors.white24 : Colors.transparent,
        ),
      );
    }

    final tile = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: true,
        selected: active,
        label: widget.item.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: decoration,
            child: ClipRRect(
              borderRadius: radius,
              child: Stack(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: widget.compact ? 44 : null,
                    padding: widget.compact
                        ? EdgeInsets.zero
                        : EdgeInsets.fromLTRB(active ? 16 : 14, 11, 14, 11),
                    child: content,
                  ),
                  // Glowing marker on the left edge: tall and solid on the
                  // active tile, a short one on hover.
                  if (active || _hovered)
                    Positioned.fill(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          width: active ? 6 : 4,
                          height: active ? 32 : 20,
                          decoration: BoxDecoration(
                            // Department colour on the white active tile,
                            // soft cream on hover.
                            color: active
                                ? widget.chrome
                                : AppColors.dashboardBackground
                                    .withValues(alpha: 0.7),
                            borderRadius: const BorderRadius.horizontal(
                              right: Radius.circular(999),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return widget.compact
        ? Tooltip(message: widget.item.label, child: tile)
        : tile;
  }
}
