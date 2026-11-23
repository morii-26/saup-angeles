import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/admin/discovered_station.dart';
import '/providers/admin/station_discovery_provider.dart';
import '/repositories/admin/station_discovery_repository.dart';
import '/state/admin/station_discovery_state.dart';

class StationDiscoveryViewModel extends Notifier<StationDiscoveryState> {
  @override
  StationDiscoveryState build() => const StationDiscoveryState();

  /// Calls Google (through the Cloud Function). Costs API usage, so it only
  /// runs when the Super Admin presses the button.
  Future<void> discover() async {
    if (state.isBusy) return;

    state = state.copyWith(isDiscovering: true, errorMessage: null);

    try {
      final result = await ref.read(stationDiscoveryRepositoryProvider).discover();

      state = state.copyWith(
        isDiscovering: false,
        hasDiscovered: true,
        stats: result.stats,
        warnings: result.warnings,
        rows: result.stations.map(_initialRow).toList(),
      );
    } on StationDiscoveryException catch (e) {
      state = state.copyWith(isDiscovering: false, errorMessage: e.message);
    } catch (_) {
      state = state.copyWith(
        isDiscovering: false,
        errorMessage: 'Could not search Google Places. Try again.',
      );
    }
  }

  /// What a row starts as. Already-known stations default to "link"; new
  /// ones are pre-selected only when the department is reasonably certain
  /// and the address says Angeles, so a bulk import does not pull in
  /// guesses.
  DiscoveryRow _initialRow(DiscoveredStation s) {
    final existing = s.match != null && s.match!.strength != MatchStrength.possible;

    return DiscoveryRow(
      station: s,
      type: s.inferredType,
      action: existing ? ImportAction.link : ImportAction.create,
      selected: s.match == null &&
          s.confidence != ClassificationConfidence.low &&
          s.addressMentionsAngeles,
    );
  }

  void _updateRow(String placeId, DiscoveryRow Function(DiscoveryRow) change) {
    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          if (r.station.placeId == placeId && !r.isDone) change(r) else r,
      ],
    );
  }

  void toggle(String placeId, bool selected) =>
      _updateRow(placeId, (r) => r.copyWith(selected: selected));

  void setType(String placeId, EmergencyType type) =>
      _updateRow(placeId, (r) => r.copyWith(type: type));

  void setAction(String placeId, ImportAction action) =>
      _updateRow(placeId, (r) => r.copyWith(action: action));

  /// Selects or clears every row that is currently visible and still open.
  void setAllVisible(bool selected) {
    final ids = {for (final r in state.visibleRows) r.station.placeId};

    state = state.copyWith(
      rows: [
        for (final r in state.rows)
          if (ids.contains(r.station.placeId) && !r.isDone)
            r.copyWith(selected: selected)
          else
            r,
      ],
    );
  }

  void setQuery(String query) => state = state.copyWith(query: query);

  void setTypeFilter(EmergencyType? type) =>
      state = state.copyWith(typeFilter: type);

  void setStatusFilter(DiscoveryStatusFilter filter) =>
      state = state.copyWith(statusFilter: filter);

  void setImportAsActive(bool value) =>
      state = state.copyWith(importAsActive: value);

  /// Sends the selected rows. The server re-checks for duplicates, so a
  /// stale preview cannot create one.
  Future<StationImportResult?> importSelected() async {
    if (state.isBusy) return null;

    final selected = state.selectedRows;

    if (selected.isEmpty) return null;

    state = state.copyWith(isImporting: true, errorMessage: null);

    final items = [
      for (final r in selected)
        StationImportItem(
          action: r.action,
          station: r.station,
          type: r.type,
          stationId: r.stationId,
          linkStationId: r.action == ImportAction.link
              ? (r.station.match?.stationId ?? '')
              : '',
        ),
    ];

    try {
      final result = await ref
          .read(stationDiscoveryRepositoryProvider)
          .importStations(items, isActive: state.importAsActive);
      final byPlace = {for (final o in result.outcomes) o.placeId: o};

      state = state.copyWith(
        isImporting: false,
        lastImport: result,
        rows: [
          for (final r in state.rows)
            if (byPlace.containsKey(r.station.placeId))
              r.copyWith(
                outcome: byPlace[r.station.placeId],
                selected: byPlace[r.station.placeId]!.status ==
                        ImportStatus.failed
                    ? r.selected
                    : false,
              )
            else
              r,
        ],
      );

      return result;
    } on StationDiscoveryException catch (e) {
      state = state.copyWith(isImporting: false, errorMessage: e.message);
    } catch (_) {
      state = state.copyWith(
        isImporting: false,
        errorMessage: 'Could not import the stations. Try again.',
      );
    }

    return null;
  }
}
