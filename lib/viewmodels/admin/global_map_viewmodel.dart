import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/providers/admin/global_map_provider.dart';
import '/providers/admin/global_report_provider.dart';
import '/state/admin/global_map_state.dart';

class GlobalMapViewModel extends Notifier<GlobalMapState> {
  @override
  GlobalMapState build() => const GlobalMapState();

  // Every filter change returns the side table to page 1, so a narrower
  // result never leaves the admin on a page that no longer exists.

  /// Reports <-> Agencies. Clears both selections (an item of the other mode
  /// can't be selected here) and asks the map to frame the new pins.
  void setMode(GlobalMapMode mode) {
    if (mode == state.mode) return;

    state = state.copyWith(
      mode: mode,
      page: 0,
      selectedId: null,
      selectedAgencyId: null,
      fitToken: state.fitToken + 1,
    );
  }

  void toggleDepartment(EmergencyType type) {
    final next = {...state.departments};

    if (!next.add(type)) next.remove(type);

    state = state.copyWith(departments: next, page: 0);
  }

  void setIncludeResolved(bool value) {
    state = state.copyWith(includeResolved: value, page: 0);
  }

  void setIncludeInactive(bool value) {
    state = state.copyWith(includeInactive: value, page: 0);
  }

  void setShowStations(bool value) {
    state = state.copyWith(showStations: value);
  }

  void setMapType(MapType type) {
    state = state.copyWith(mapType: type);
  }

  // ─── Paging ──────────────────────────────────────────────────────────────

  int _totalItems() => state.mode == GlobalMapMode.agencies
      ? ref.read(globalMapAgenciesProvider).length
      : ref.read(globalMapReportsProvider).length;

  void nextPage() {
    final pages = max(1, (_totalItems() / kGlobalMapPageSize).ceil());

    if (state.page < pages - 1) state = state.copyWith(page: state.page + 1);
  }

  void previousPage() {
    if (state.page > 0) state = state.copyWith(page: state.page - 1);
  }

  /// Page that holds the item at [index] of the current list (or the current
  /// page when it isn't in the list).
  int _pageOfIndex(int index) =>
      index < 0 ? state.page : index ~/ kGlobalMapPageSize;

  // ─── Selection ───────────────────────────────────────────────────────────

  /// List click: highlight the report and fly to it. Marker tap passes
  /// [focus] false: highlight only. Either way the table jumps to the page
  /// that contains the report.
  void select(String reportId, {bool focus = true}) {
    final index = ref
        .read(globalMapReportsProvider)
        .indexWhere((r) => r.reportID == reportId);

    state = state.copyWith(
      selectedId: reportId,
      page: _pageOfIndex(index),
      focusToken: focus ? state.focusToken + 1 : state.focusToken,
    );
  }

  /// Agencies mode: same as [select], for an agency (station ID).
  void selectAgency(String agencyId, {bool focus = true}) {
    final index = ref
        .read(globalMapAgenciesProvider)
        .indexWhere((a) => a.id == agencyId);

    state = state.copyWith(
      selectedAgencyId: agencyId,
      page: _pageOfIndex(index),
      focusToken: focus ? state.focusToken + 1 : state.focusToken,
    );
  }

  void clearSelection() {
    if (state.selectedId == null && state.selectedAgencyId == null) return;

    state = state.copyWith(selectedId: null, selectedAgencyId: null);
  }

  void requestFit() {
    state = state.copyWith(fitToken: state.fitToken + 1);
  }

  /// "Show on map" from the All Reports table: switch to Reports mode, make
  /// sure the report's pin is actually visible (its department on, resolved
  /// shown if needed), then select and focus it.
  void showReport(String reportId) {
    ReportModel? report;

    for (final r in ref.read(globalReportsProvider).value ?? const []) {
      if (r.reportID == reportId) report = r;
    }

    if (report == null) return;

    final departments = {...state.departments, report.emergencyType};
    final includeResolved =
        state.includeResolved || report.status == ReportStatus.resolved;

    // The list the map will show once these filters are applied, so the page
    // index is worked out against the right list.
    final visible = (ref.read(globalReportsProvider).value ?? const <ReportModel>[])
        .where(
          (r) =>
              departments.contains(r.emergencyType) &&
              (includeResolved || r.status != ReportStatus.resolved),
        )
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final index = visible.indexWhere((r) => r.reportID == reportId);

    state = state.copyWith(
      mode: GlobalMapMode.reports,
      departments: departments,
      includeResolved: includeResolved,
      selectedId: reportId,
      selectedAgencyId: null,
      page: index < 0 ? 0 : index ~/ kGlobalMapPageSize,
      focusToken: state.focusToken + 1,
    );
  }
}
