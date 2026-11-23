import '/enum/emergency_type.dart';
import '/models/admin/discovered_station.dart';

enum DiscoveryStatusFilter { actionable, existing, all }

/// One line of the review list: the discovered place plus the Super Admin's
/// choices for it.
class DiscoveryRow {
  final DiscoveredStation station;
  final bool selected;
  final EmergencyType type;
  final ImportAction action;

  /// Custom Station ID for a new station (blank = automatic).
  final String stationId;

  /// Set once the server has processed this row.
  final StationImportOutcome? outcome;

  const DiscoveryRow({
    required this.station,
    required this.selected,
    required this.type,
    required this.action,
    this.stationId = '',
    this.outcome,
  });

  /// Exact and strong matches are the same place; only "possible" is a hint.
  bool get isExisting =>
      station.match != null && station.match!.strength != MatchStrength.possible;

  bool get isPossibleDuplicate =>
      station.match?.strength == MatchStrength.possible;

  bool get isDone =>
      outcome != null &&
      (outcome!.status == ImportStatus.created ||
          outcome!.status == ImportStatus.linked ||
          outcome!.status == ImportStatus.skipped);

  DiscoveryRow copyWith({
    bool? selected,
    EmergencyType? type,
    ImportAction? action,
    String? stationId,
    StationImportOutcome? outcome,
  }) {
    return DiscoveryRow(
      station: station,
      selected: selected ?? this.selected,
      type: type ?? this.type,
      action: action ?? this.action,
      stationId: stationId ?? this.stationId,
      outcome: outcome ?? this.outcome,
    );
  }
}

class StationDiscoveryState {
  final bool isDiscovering;
  final bool isImporting;
  final bool hasDiscovered;
  final String? errorMessage;
  final DiscoveryStats stats;
  final List<String> warnings;
  final List<DiscoveryRow> rows;
  final String query;
  final EmergencyType? typeFilter;
  final DiscoveryStatusFilter statusFilter;
  final bool importAsActive;
  final StationImportResult? lastImport;

  const StationDiscoveryState({
    this.isDiscovering = false,
    this.isImporting = false,
    this.hasDiscovered = false,
    this.errorMessage,
    this.stats = const DiscoveryStats(),
    this.warnings = const [],
    this.rows = const [],
    this.query = '',
    this.typeFilter,
    this.statusFilter = DiscoveryStatusFilter.actionable,
    this.importAsActive = false,
    this.lastImport,
  });

  bool get isBusy => isDiscovering || isImporting;

  /// Rows that pass the search box and the filters.
  List<DiscoveryRow> get visibleRows {
    final q = query.trim().toLowerCase();

    return rows.where((r) {
      if (typeFilter != null && r.type != typeFilter) return false;

      switch (statusFilter) {
        case DiscoveryStatusFilter.actionable:
          if (r.isExisting && !r.isDone) return false;
        case DiscoveryStatusFilter.existing:
          if (!r.isExisting && !r.isDone) return false;
        case DiscoveryStatusFilter.all:
          break;
      }

      if (q.isEmpty) return true;

      return r.station.name.toLowerCase().contains(q) ||
          r.station.address.toLowerCase().contains(q);
    }).toList();
  }

  /// Rows that would be sent on import.
  List<DiscoveryRow> get selectedRows =>
      rows.where((r) => r.selected && !r.isDone).toList();

  int get newCount => rows.where((r) => !r.isExisting).length;
  int get existingCount => rows.where((r) => r.isExisting).length;

  StationDiscoveryState copyWith({
    bool? isDiscovering,
    bool? isImporting,
    bool? hasDiscovered,
    Object? errorMessage = _noChange,
    DiscoveryStats? stats,
    List<String>? warnings,
    List<DiscoveryRow>? rows,
    String? query,
    Object? typeFilter = _noChange,
    DiscoveryStatusFilter? statusFilter,
    bool? importAsActive,
    StationImportResult? lastImport,
  }) {
    return StationDiscoveryState(
      isDiscovering: isDiscovering ?? this.isDiscovering,
      isImporting: isImporting ?? this.isImporting,
      hasDiscovered: hasDiscovered ?? this.hasDiscovered,
      errorMessage: identical(errorMessage, _noChange)
          ? this.errorMessage
          : errorMessage as String?,
      stats: stats ?? this.stats,
      warnings: warnings ?? this.warnings,
      rows: rows ?? this.rows,
      query: query ?? this.query,
      typeFilter: identical(typeFilter, _noChange)
          ? this.typeFilter
          : typeFilter as EmergencyType?,
      statusFilter: statusFilter ?? this.statusFilter,
      importAsActive: importAsActive ?? this.importAsActive,
      lastImport: lastImport ?? this.lastImport,
    );
  }
}

const _noChange = Object();
