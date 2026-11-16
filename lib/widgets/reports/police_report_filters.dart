import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/state/report_filter_state.dart';
import '/viewmodels/report_filter_viewmodel.dart';
import '/widgets/reports/police_filter_controls.dart';

/// Police-only filter row for the dispatcher: All / Emergency /
/// Non-Emergency, plus a Concern Type dropdown that appears only while
/// Non-Emergency is selected.
///
/// Shared by Live Incidents and Reports. Each passes its own
/// [filterProvider] (liveIncidentsFilterProvider / reportsFilterProvider)
/// so the two tabs stay independent, and an [onChanged] that resets that
/// tab's pagination to page one.
///
/// The controls themselves live in [PoliceFilterControls] (also used by the
/// Super Admin's All Reports tab). The caller decides whether to show this
/// row: gate it on isPoliceDispatcherProvider.
class PoliceReportFilters extends ConsumerWidget {
  final NotifierProvider<ReportFilterViewModel, ReportFilterState>
      filterProvider;
  final VoidCallback onChanged;

  const PoliceReportFilters({
    super.key,
    required this.filterProvider,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(filterProvider);
    final notifier = ref.read(filterProvider.notifier);

    return PoliceFilterControls(
      emergencyFilter: filter.emergencyFilter,
      concernType: filter.policeConcernType,
      onEmergencyChanged: (value) {
        notifier.filterByEmergency(value);
        onChanged();
      },
      onConcernTypeChanged: (type) {
        notifier.filterByPoliceConcernType(type);
        onChanged();
      },
    );
  }
}
