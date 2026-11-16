import 'package:flutter/material.dart';

import '/enum/police_concern_type.dart';
import '/enum/police_emergency_filter.dart';
import '/utils/app_colors.dart';
import '/utils/glass_dashboard_theme.dart';
import '/widgets/glass/glass_dropdown.dart';
import '/widgets/reports/report_detail_dialog.dart'
    show policeConcernTypeLabel;

/// The police filter controls themselves: All / Emergency / Non-Emergency,
/// and a Concern Type dropdown that exists only while Non-Emergency is
/// selected.
///
/// Pure UI: it holds no state and knows no provider, so the dispatcher
/// (PoliceReportFilters, ReportFilterViewModel) and the Super Admin
/// (GlobalReportsViewModel) both use it. The caller decides when to show it
/// (dispatcher is police / Super Admin department == Police).
class PoliceFilterControls extends StatelessWidget {
  final PoliceEmergencyFilter emergencyFilter;
  final PoliceConcernTypeEnum? concernType;
  final ValueChanged<PoliceEmergencyFilter> onEmergencyChanged;
  final ValueChanged<PoliceConcernTypeEnum?> onConcernTypeChanged;

  const PoliceFilterControls({
    super.key,
    required this.emergencyFilter,
    required this.concernType,
    required this.onEmergencyChanged,
    required this.onConcernTypeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final glass = isGlass(context);

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SegmentedButton<PoliceEmergencyFilter>(
          showSelectedIcon: false,
          // Glass theme: the segmented-button theme styles it (red accent).
          style: glass
              ? SegmentedButton.styleFrom(visualDensity: VisualDensity.compact)
              : SegmentedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  selectedForegroundColor: AppColors.brand,
                  selectedBackgroundColor:
                      AppColors.brand.withValues(alpha: 0.12),
                ),
          segments: [
            for (final option in PoliceEmergencyFilter.values)
              ButtonSegment(value: option, label: Text(option.label)),
          ],
          selected: {emergencyFilter},
          onSelectionChanged: (selection) =>
              onEmergencyChanged(selection.first),
        ),
        if (emergencyFilter == PoliceEmergencyFilter.nonEmergency)
          if (glass)
            GlassDropdown<PoliceConcernTypeEnum?>(
              value: concernType,
              hint: 'Concern Type',
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text('All Concern Types'),
                ),
                ...PoliceConcernTypeEnum.values.map(
                  (type) => DropdownMenuItem(
                    value: type,
                    child: Text(policeConcernTypeLabel(type)),
                  ),
                ),
              ],
              onChanged: onConcernTypeChanged,
            )
          else
            DropdownButton<PoliceConcernTypeEnum?>(
              value: concernType,
              hint: const Text('Concern Type'),
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text('All Concern Types'),
                ),
                ...PoliceConcernTypeEnum.values.map(
                  (type) => DropdownMenuItem(
                    value: type,
                    child: Text(policeConcernTypeLabel(type)),
                  ),
                ),
              ],
              onChanged: onConcernTypeChanged,
            ),
      ],
    );
  }
}
