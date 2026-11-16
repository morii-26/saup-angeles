import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';
import '/enum/report_priority.dart';
import 'incident_pin_icon.dart';
import 'pin_style.dart';
import 'station_pin_icon.dart';

typedef _IncidentKey = (EmergencyType, ReportPriorityEnum, bool);
typedef _StationKey = (EmergencyType, bool, StationKind, bool);

/// Every incident pin variant, drawn once up front so markers can pick an
/// icon synchronously while the map builds its marker set.
/// 3 departments x 4 priorities x 2 (normal / selected) = 24 small PNGs.
class IncidentPinSet {
  final Map<_IncidentKey, BitmapDescriptor> _icons;

  IncidentPinSet._(this._icons);

  /// [colorOf] decides the pin colour per department, so the dispatcher map
  /// and the Super Admin map can keep their own palettes.
  static Future<IncidentPinSet> build({
    required Color Function(EmergencyType type) colorOf,
  }) async {
    final icons = <_IncidentKey, BitmapDescriptor>{};

    await Future.wait([
      for (final type in EmergencyType.values)
        for (final priority in ReportPriorityEnum.values)
          for (final selected in const [false, true])
            buildIncidentPinIcon(
              type: type,
              color: colorOf(type),
              priority: priority,
              selected: selected,
            ).then((icon) => icons[(type, priority, selected)] = icon),
    ]);

    return IncidentPinSet._(icons);
  }

  BitmapDescriptor? pinFor(
    EmergencyType type,
    ReportPriorityEnum priority, {
    bool selected = false,
  }) =>
      _icons[(type, priority, selected)];
}

/// Every station pin variant:
/// 3 departments x active/inactive x 3 kinds x normal/selected = 36 PNGs.
class StationPinSet {
  final Map<_StationKey, BitmapDescriptor> _icons;

  StationPinSet._(this._icons);

  static Future<StationPinSet> build({
    required Color Function(EmergencyType type) colorOf,
  }) async {
    final icons = <_StationKey, BitmapDescriptor>{};

    await Future.wait([
      for (final type in EmergencyType.values)
        for (final active in const [true, false])
          for (final kind in StationKind.values)
            for (final selected in const [false, true])
              buildStationPinIcon(
                type: type,
                color: colorOf(type),
                isActive: active,
                kind: kind,
                selected: selected,
              ).then((icon) => icons[(type, active, kind, selected)] = icon),
    ]);

    return StationPinSet._(icons);
  }

  BitmapDescriptor? pinFor(
    EmergencyType type, {
    bool isActive = true,
    StationKind kind = StationKind.station,
    bool selected = false,
  }) =>
      _icons[(type, isActive, kind, selected)];
}
