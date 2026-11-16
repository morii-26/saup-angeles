import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/fire_type.dart';
import '/state/report_filter_state.dart';
import '/utils/glass_dashboard_theme.dart';
import '/viewmodels/report_filter_viewmodel.dart';
import '/widgets/glass/glass_dropdown.dart';

/// The Fire Type dropdown itself. Pure UI (no state, no provider) so the
/// dispatcher ([FireReportFilters]) and the Super Admin's All Reports tab
/// share it. The caller decides when to show it (dispatcher is fire / Super
/// Admin department == Fire).
class FireTypeFilterControls extends StatelessWidget {
  final FireTypeEnum? fireType;
  final ValueChanged<FireTypeEnum?> onFireTypeChanged;

  const FireTypeFilterControls({
    super.key,
    required this.fireType,
    required this.onFireTypeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final items = <DropdownMenuItem<FireTypeEnum?>>[
      const DropdownMenuItem(value: null, child: Text('All Fire Types')),
      for (final type in FireTypeEnum.values)
        DropdownMenuItem(value: type, child: Text(type.label)),
    ];

    if (isGlass(context)) {
      return GlassDropdown<FireTypeEnum?>(
        value: fireType,
        hint: 'Fire Type',
        items: items,
        onChanged: onFireTypeChanged,
      );
    }

    return DropdownButton<FireTypeEnum?>(
      value: fireType,
      hint: const Text('Fire Type'),
      items: items,
      onChanged: onFireTypeChanged,
    );
  }
}

/// Fire-only filter for the dispatcher, shared by Live Incidents and Reports.
/// Each passes its own [filterProvider] so the two tabs stay independent, and
/// an [onChanged] that returns that tab's pagination to page one. The caller
/// gates it on isFireDispatcherProvider.
class FireReportFilters extends ConsumerWidget {
  final NotifierProvider<ReportFilterViewModel, ReportFilterState>
      filterProvider;
  final VoidCallback onChanged;

  const FireReportFilters({
    super.key,
    required this.filterProvider,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(filterProvider);
    final notifier = ref.read(filterProvider.notifier);

    return FireTypeFilterControls(
      fireType: filter.fireType,
      onFireTypeChanged: (type) {
        notifier.filterByFireType(type);
        onChanged();
      },
    );
  }
}
