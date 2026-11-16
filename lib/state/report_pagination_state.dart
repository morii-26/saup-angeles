class ReportPaginationState {
  final int currentPage; // zero-based
  final int pageSize;

  const ReportPaginationState({this.currentPage = 0, this.pageSize = 10});

  ReportPaginationState copyWith({int? currentPage, int? pageSize}) {
    return ReportPaginationState(
      currentPage: currentPage ?? this.currentPage,
      pageSize: pageSize ?? this.pageSize,
    );
  }
}