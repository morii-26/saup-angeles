/// Which reports are ticked for bulk PDF export, and whether an export is
/// running. Selection survives page changes and filter changes on purpose, so
/// a dispatcher can collect reports from several pages before exporting.
class ReportExportState {
  final Set<String> selectedIds;
  final bool isExporting;

  const ReportExportState({
    this.selectedIds = const {},
    this.isExporting = false,
  });

  ReportExportState copyWith({Set<String>? selectedIds, bool? isExporting}) {
    return ReportExportState(
      selectedIds: selectedIds ?? this.selectedIds,
      isExporting: isExporting ?? this.isExporting,
    );
  }
}
