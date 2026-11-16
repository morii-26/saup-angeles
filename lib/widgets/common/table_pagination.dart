import 'package:flutter/material.dart';

import '/models/page_slice.dart';
import '/utils/app_colors.dart';
import '/utils/glass_dashboard_theme.dart';
import '/utils/glass_theme.dart';
import '/widgets/glass/glass_dropdown.dart';

/// Scrolls [child] sideways when it is wider than the space it has, with a
/// scrollbar that is ALWAYS visible (the default only appears while
/// scrolling, so on a narrow window people never found out a table was cut
/// off). When there is room, [child] simply fills the width.
///
/// Give it a [minWidth] to keep a table from squeezing below that width; it
/// then scrolls instead.
class HorizontalScrollArea extends StatefulWidget {
  const HorizontalScrollArea({super.key, required this.child, this.minWidth = 0});

  final Widget child;
  final double minWidth;

  @override
  State<HorizontalScrollArea> createState() => _HorizontalScrollAreaState();
}

class _HorizontalScrollAreaState extends State<HorizontalScrollArea> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
        final width = available > widget.minWidth ? available : widget.minWidth;

        return Scrollbar(
          controller: _controller,
          thumbVisibility: true,
          trackVisibility: true,
          child: SingleChildScrollView(
            controller: _controller,
            scrollDirection: Axis.horizontal,
            // Room for the scrollbar under the last row.
            padding: const EdgeInsets.only(bottom: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: width),
              child: widget.child,
            ),
          ),
        );
      },
    );
  }
}

/// Slices [items] into pages and shows the current page with a
/// [TablePaginationBar] under it (rows per page, page numbers, previous /
/// next). The table itself is whatever [builder] returns for the visible rows,
/// so any table or list can be paged without changing how it is drawn.
///
/// The page survives live updates (it only moves when it no longer exists, for
/// example after rows are deleted). Pass a [resetKey] built from the sort and
/// filter settings to go back to the first page when those change.
class PaginatedTableView<T> extends StatefulWidget {
  const PaginatedTableView({
    super.key,
    required this.items,
    required this.builder,
    this.pageSizes = const [10, 25, 50],
    this.initialPageSize = 10,
    this.resetKey,
  });

  final List<T> items;
  final Widget Function(BuildContext context, List<T> pageItems) builder;
  final List<int> pageSizes;
  final int initialPageSize;
  final Object? resetKey;

  @override
  State<PaginatedTableView<T>> createState() => _PaginatedTableViewState<T>();
}

class _PaginatedTableViewState<T> extends State<PaginatedTableView<T>> {
  int _page = 0;
  late int _pageSize = widget.pageSizes.contains(widget.initialPageSize)
      ? widget.initialPageSize
      : widget.pageSizes.first;

  @override
  void didUpdateWidget(covariant PaginatedTableView<T> oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.resetKey != oldWidget.resetKey) _page = 0;
  }

  @override
  Widget build(BuildContext context) {
    final slice = PageSlice.of(widget.items, _page, _pageSize);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.builder(context, slice.items),
        if (widget.items.isNotEmpty) ...[
          const Divider(height: 1, color: AppColors.border),
          TablePaginationBar(
            page: slice,
            pageSize: _pageSize,
            pageSizes: widget.pageSizes,
            onPageSize: (size) => setState(() {
              // Keep the first visible row on screen when the page size changes.
              final firstRow = slice.currentPage * _pageSize;

              _pageSize = size;
              _page = firstRow ~/ size;
            }),
            onPage: (page) => setState(() => _page = page),
          ),
        ],
      ],
    );
  }
}

/// "Rows per page [10 v]   Showing 1-10 of 42        < 1 2 3 ... 5 >"
class TablePaginationBar extends StatelessWidget {
  const TablePaginationBar({
    super.key,
    required this.page,
    required this.pageSize,
    required this.pageSizes,
    required this.onPageSize,
    required this.onPage,
  });

  final PageSlice<dynamic> page;
  final int pageSize;
  final List<int> pageSizes;
  final ValueChanged<int> onPageSize;
  final ValueChanged<int> onPage;

  /// Page numbers to show, 0-based, with -1 standing for "...". Always the
  /// first, the last and the neighbours of the current page.
  static List<int> window(int current, int total) {
    if (total <= 7) return [for (var i = 0; i < total; i++) i];

    final pages = <int>{0, total - 1, current - 1, current, current + 1};

    if (current <= 2) pages.addAll([1, 2, 3]);
    if (current >= total - 3) pages.addAll([total - 4, total - 3, total - 2]);

    final sorted = pages.where((p) => p >= 0 && p < total).toList()..sort();
    final result = <int>[];

    for (var i = 0; i < sorted.length; i++) {
      if (i > 0 && sorted[i] - sorted[i - 1] > 1) result.add(-1);
      result.add(sorted[i]);
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    final current = page.currentPage;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 24,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Rows per page',
                style: TextStyle(fontSize: 12, color: AppColors.text2),
              ),
              const SizedBox(width: 8),
              if (isGlass(context))
                GlassDropdown<int>(
                  value: pageSize,
                  height: 32,
                  items: [
                    for (final size in pageSizes)
                      DropdownMenuItem(value: size, child: Text('$size')),
                  ],
                  onChanged: (size) {
                    if (size != null) onPageSize(size);
                  },
                )
              else
                DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: pageSize,
                    isDense: true,
                    style:
                        const TextStyle(fontSize: 12.5, color: AppColors.text1),
                    items: [
                      for (final size in pageSizes)
                        DropdownMenuItem(value: size, child: Text('$size')),
                    ],
                    onChanged: (size) {
                      if (size != null) onPageSize(size);
                    },
                  ),
                ),
              const SizedBox(width: 16),
              Text(
                'Showing ${page.startIndex}-${page.endIndex} of ${page.totalItems}',
                style: const TextStyle(fontSize: 12, color: AppColors.text2),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Previous page',
                visualDensity: VisualDensity.compact,
                onPressed: page.hasPrevious ? () => onPage(current - 1) : null,
                icon: const Icon(Icons.chevron_left, size: 20),
              ),
              for (final p in window(current, page.totalPages))
                if (p == -1)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text('...', style: TextStyle(color: AppColors.text2)),
                  )
                else
                  _PageNumber(
                    number: p + 1,
                    selected: p == current,
                    onTap: () => onPage(p),
                  ),
              IconButton(
                tooltip: 'Next page',
                visualDensity: VisualDensity.compact,
                onPressed: page.hasNext ? () => onPage(current + 1) : null,
                icon: const Icon(Icons.chevron_right, size: 20),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PageNumber extends StatelessWidget {
  const _PageNumber({
    required this.number,
    required this.selected,
    required this.onTap,
  });

  final int number;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Page $number',
        child: InkWell(
          onTap: selected ? null : onTap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: selected
                  ? (isGlass(context) ? GlassColors.themeRed : AppColors.brand)
                  : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? Colors.white : AppColors.text1,
              ),
            ),
          ),
        ),
      ),
    );
  }
}