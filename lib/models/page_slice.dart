import 'dart:math';

/// One page of any list, for custom Previous/Next pagination (the same shape
/// as ReportPage, but generic so the Global Map can page reports AND agencies).
class PageSlice<T> {
  final List<T> items;

  /// Zero-based.
  final int currentPage;
  final int totalPages;
  final int totalItems;

  /// 1-based position of the first / last item shown (both 0 when empty).
  final int startIndex;
  final int endIndex;

  const PageSlice({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.startIndex,
    required this.endIndex,
  });

  bool get hasPrevious => currentPage > 0;
  bool get hasNext => currentPage < totalPages - 1;

  /// Slices [all] into pages of [pageSize]. [page] is clamped into range, so
  /// a live list that shrinks while the user is on the last page lands on the
  /// new last page instead of an empty one.
  factory PageSlice.of(List<T> all, int page, int pageSize) {
    final totalPages = max(1, (all.length / pageSize).ceil());
    final current = page.clamp(0, totalPages - 1);
    final start = current * pageSize;
    final end = min(start + pageSize, all.length);

    return PageSlice(
      items: all.sublist(start, end),
      currentPage: current,
      totalPages: totalPages,
      totalItems: all.length,
      startIndex: all.isEmpty ? 0 : start + 1,
      endIndex: end,
    );
  }
}
