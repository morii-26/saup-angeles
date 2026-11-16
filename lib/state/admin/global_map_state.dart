import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';

const Object _noChange = Object();

/// Rows per page in the Global Map side table (reports and agencies).
const int kGlobalMapPageSize = 10;

/// What the Global Map shows: incident reports or registered agencies.
enum GlobalMapMode {
  reports,
  agencies;

  String get label => switch (this) {
        GlobalMapMode.reports => 'Reports',
        GlobalMapMode.agencies => 'Agencies',
      };
}

class GlobalMapState {
  final GlobalMapMode mode;

  /// Departments whose pins are shown (both modes).
  final Set<EmergencyType> departments;

  /// Reports mode. Resolved reports are history, so they are hidden unless
  /// asked for.
  final bool includeResolved;

  /// Agencies mode: also show agencies that were switched off.
  final bool includeInactive;

  /// Reports mode only: draw the agency pins under the incident pins.
  final bool showStations;

  final MapType mapType;

  /// Reports mode: the report whose info card is open / pin is highlighted.
  final String? selectedId;

  /// Agencies mode: the selected agency (emergencyServices document ID).
  final String? selectedAgencyId;

  /// Bumped when the camera should fly to the selected item (list click,
  /// "Show on map"). Marker taps don't bump it: the admin is already there.
  final int focusToken;

  /// Bumped by the "Fit all" button and whenever the mode changes.
  final int fitToken;

  /// Zero-based page of the side table. Reset to 0 whenever the mode or a
  /// filter changes.
  final int page;

  const GlobalMapState({
    this.mode = GlobalMapMode.reports,
    this.departments = const {
      EmergencyType.police,
      EmergencyType.fire,
      EmergencyType.medical,
    },
    this.includeResolved = false,
    this.includeInactive = true,
    this.showStations = false,
    this.mapType = MapType.normal,
    this.selectedId,
    this.selectedAgencyId,
    this.focusToken = 0,
    this.fitToken = 0,
    this.page = 0,
  });

  GlobalMapState copyWith({
    GlobalMapMode? mode,
    Set<EmergencyType>? departments,
    bool? includeResolved,
    bool? includeInactive,
    bool? showStations,
    MapType? mapType,
    Object? selectedId = _noChange,
    Object? selectedAgencyId = _noChange,
    int? focusToken,
    int? fitToken,
    int? page,
  }) {
    return GlobalMapState(
      mode: mode ?? this.mode,
      departments: departments ?? this.departments,
      includeResolved: includeResolved ?? this.includeResolved,
      includeInactive: includeInactive ?? this.includeInactive,
      showStations: showStations ?? this.showStations,
      mapType: mapType ?? this.mapType,
      selectedId: identical(selectedId, _noChange)
          ? this.selectedId
          : selectedId as String?,
      selectedAgencyId: identical(selectedAgencyId, _noChange)
          ? this.selectedAgencyId
          : selectedAgencyId as String?,
      focusToken: focusToken ?? this.focusToken,
      fitToken: fitToken ?? this.fitToken,
      page: page ?? this.page,
    );
  }
}
