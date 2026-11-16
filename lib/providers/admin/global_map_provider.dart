import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/admin/emergency_service_model.dart';
import '/models/page_slice.dart';
import '/models/report_model.dart';
import '/state/admin/global_map_state.dart';
import '/viewmodels/admin/global_map_viewmodel.dart';
import 'emergency_service_provider.dart';
import 'global_report_provider.dart';

final globalMapProvider =
    NotifierProvider<GlobalMapViewModel, GlobalMapState>(
  GlobalMapViewModel.new,
);

// ─── Reports mode ──────────────────────────────────────────────────────────

/// The reports drawn on the map (and listed beside it): department toggles
/// and the resolved switch applied to the same global stream the reports
/// table uses. Newest first.
final globalMapReportsProvider = Provider<List<ReportModel>>((ref) {
  final all = ref.watch(globalReportsProvider).value ?? const <ReportModel>[];
  final s = ref.watch(globalMapProvider);

  return all
      .where(
        (r) =>
            s.departments.contains(r.emergencyType) &&
            (s.includeResolved || r.status != ReportStatus.resolved),
      )
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
});

/// Per-department counts for the toggle chips. Ignores which departments
/// are switched on, so a hidden department still shows how many it has.
final globalMapCountsProvider = Provider<Map<EmergencyType, int>>((ref) {
  final all = ref.watch(globalReportsProvider).value ?? const <ReportModel>[];
  final includeResolved =
      ref.watch(globalMapProvider.select((s) => s.includeResolved));

  final counts = {for (final t in EmergencyType.values) t: 0};

  for (final r in all) {
    if (!includeResolved && r.status == ReportStatus.resolved) continue;
    counts[r.emergencyType] = counts[r.emergencyType]! + 1;
  }

  return counts;
});

/// The current page of the Reports-mode table.
final globalMapReportsPageProvider = Provider<PageSlice<ReportModel>>((ref) {
  final all = ref.watch(globalMapReportsProvider);
  final page = ref.watch(globalMapProvider.select((s) => s.page));

  return PageSlice.of(all, page, kGlobalMapPageSize);
});

// ─── Agencies mode ─────────────────────────────────────────────────────────

/// The agencies listed beside the map: department toggles and the inactive
/// switch applied to the live `emergencyServices` stream. Grouped by
/// department, then by station ID.
final globalMapAgenciesProvider = Provider<List<EmergencyServiceModel>>((ref) {
  final all =
      ref.watch(emergencyServicesProvider).value ?? const <EmergencyServiceModel>[];
  final s = ref.watch(globalMapProvider);

  return all
      .where(
        (a) =>
            s.departments.contains(a.type) && (s.includeInactive || a.isActive),
      )
      .toList()
    ..sort((a, b) {
      final byType = a.type.index.compareTo(b.type.index);
      return byType != 0 ? byType : a.id.compareTo(b.id);
    });
});

/// Per-department agency counts for the toggle chips (ignores which
/// departments are on, like [globalMapCountsProvider]).
final globalMapAgencyCountsProvider = Provider<Map<EmergencyType, int>>((ref) {
  final all =
      ref.watch(emergencyServicesProvider).value ?? const <EmergencyServiceModel>[];
  final includeInactive =
      ref.watch(globalMapProvider.select((s) => s.includeInactive));

  final counts = {for (final t in EmergencyType.values) t: 0};

  for (final a in all) {
    if (!includeInactive && !a.isActive) continue;
    counts[a.type] = counts[a.type]! + 1;
  }

  return counts;
});

/// The current page of the Agencies-mode table.
final globalMapAgenciesPageProvider =
    Provider<PageSlice<EmergencyServiceModel>>((ref) {
  final all = ref.watch(globalMapAgenciesProvider);
  final page = ref.watch(globalMapProvider.select((s) => s.page));

  return PageSlice.of(all, page, kGlobalMapPageSize);
});
