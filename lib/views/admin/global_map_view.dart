import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/admin/emergency_service_model.dart';
import '/models/page_slice.dart';
import '/models/report_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/admin/global_map_provider.dart';
import '/providers/admin/global_report_provider.dart';
import '/state/admin/global_map_state.dart';
import '/utils/app_colors.dart';
import '/utils/admin/date_format.dart';
import '/utils/admin/department_style.dart';
import '/widgets/admin/global_incident_map.dart';
import '/widgets/admin/report_chips.dart';

/// Split view: a paginated table on the left, the map on the right. A
/// Reports / Agencies switch decides what both show, and the department
/// chips and switches filter both, because the table and the map read the
/// same providers (globalMapReportsProvider / globalMapAgenciesProvider).
class GlobalMapView extends ConsumerWidget {
  const GlobalMapView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(globalMapProvider);
    final vm = ref.read(globalMapProvider.notifier);
    final isReports = s.mode == GlobalMapMode.reports;

    final counts = ref.watch(
      isReports ? globalMapCountsProvider : globalMapAgencyCountsProvider,
    );

    return LayoutBuilder(builder: (context, constraints) {
      // Side panel: 360px on a wide window, shrinking (not below 280) so the
      // map keeps a usable share on a narrow one.
      final panelWidth = (constraints.maxWidth * 0.35).clamp(280.0, 360.0);

      return Row(
        children: [
          Container(
            width: panelWidth,
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(right: BorderSide(color: AppColors.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<GlobalMapMode>(
                      showSelectedIcon: false,
                      style: SegmentedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        selectedForegroundColor: AppColors.brand,
                        selectedBackgroundColor:
                            AppColors.brand.withValues(alpha: 0.12),
                      ),
                      segments: const [
                        ButtonSegment(
                          value: GlobalMapMode.reports,
                          icon: Icon(Icons.assignment_outlined, size: 16),
                          label: Text('Reports'),
                        ),
                        ButtonSegment(
                          value: GlobalMapMode.agencies,
                          icon: Icon(Icons.local_hospital_outlined, size: 16),
                          label: Text('Agencies'),
                        ),
                      ],
                      selected: {s.mode},
                      onSelectionChanged: (selection) =>
                          vm.setMode(selection.first),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in EmergencyType.values)
                        FilterChip(
                          avatar: Icon(t.icon, size: 16, color: t.color),
                          label: Text('${t.label} (${counts[t]})'),
                          selected: s.departments.contains(t),
                          selectedColor: t.color.withValues(alpha: 0.15),
                          onSelected: (_) => vm.toggleDepartment(t),
                        ),
                    ],
                  ),
                ),
                if (isReports) ...[
                  SwitchListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    title: const Text('Include resolved'),
                    value: s.includeResolved,
                    onChanged: vm.setIncludeResolved,
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    title: const Text('Show stations'),
                    value: s.showStations,
                    onChanged: vm.setShowStations,
                  ),
                ] else
                  SwitchListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                    title: const Text('Include inactive'),
                    value: s.includeInactive,
                    onChanged: vm.setIncludeInactive,
                  ),
                const Divider(height: 1, color: AppColors.border),
                Expanded(
                  child: isReports
                      ? const _ReportsPanel()
                      : const _AgenciesPanel(),
                ),
              ],
            ),
          ),
          const Expanded(child: GlobalIncidentMap()),
        ],
      );
    });
  }
}

// ─── Reports mode ──────────────────────────────────────────────────────────

class _ReportsPanel extends ConsumerWidget {
  const _ReportsPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(globalMapProvider);
    final vm = ref.read(globalMapProvider.notifier);
    final total = ref.watch(globalMapReportsProvider).length;
    final page = ref.watch(globalMapReportsPageProvider);
    final stream = ref.watch(globalReportsProvider);
    final names = ref.watch(reporterNamesProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CountLine('$total incident${total == 1 ? '' : 's'} on map'),
        const Divider(height: 1, color: AppColors.border),
        Expanded(
          child: stream.isLoading && !stream.hasValue
              ? const Center(child: CircularProgressIndicator())
              : stream.hasError && !stream.hasValue
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Could not load reports. Check your Firestore '
                        'rules.\n${stream.error}',
                        style: const TextStyle(color: AppColors.error),
                      ),
                    )
                  : page.items.isEmpty
                      ? const Center(child: Text('No incidents.'))
                      : ListView.separated(
                          itemCount: page.items.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            color: AppColors.border,
                          ),
                          itemBuilder: (context, i) {
                            final r = page.items[i];

                            return _ReportTile(
                              report: r,
                              reporter: r.lockedReporterName ?? names[r.userID] ?? '',
                              selected: r.reportID == s.selectedId,
                              onTap: () => vm.select(r.reportID),
                            );
                          },
                        ),
        ),
        _PagerFooter<ReportModel>(
          page: page,
          noun: 'report',
          onPrevious: vm.previousPage,
          onNext: vm.nextPage,
        ),
      ],
    );
  }
}

class _ReportTile extends StatelessWidget {
  final ReportModel report;
  final String reporter;
  final bool selected;
  final VoidCallback onTap;

  const _ReportTile({
    required this.report,
    required this.reporter,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final r = report;

    return ListTile(
      dense: true,
      selected: selected,
      selectedTileColor: r.emergencyType.color.withValues(alpha: 0.08),
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: r.emergencyType.color.withValues(alpha: 0.15),
        child: Icon(r.emergencyType.icon, size: 16, color: r.emergencyType.color),
      ),
      title: Text(
        r.referenceNumber.isEmpty ? r.reportID : r.referenceNumber,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        '${reporter.isEmpty ? 'Unknown' : reporter}'
        ' | ${timeAgo(r.createdAt)}\n'
        '${r.description}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [PriorityChip(priority: r.priority)],
      ),
      onTap: onTap,
    );
  }
}

// ─── Agencies mode ─────────────────────────────────────────────────────────

class _AgenciesPanel extends ConsumerWidget {
  const _AgenciesPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(globalMapProvider);
    final vm = ref.read(globalMapProvider.notifier);
    final all = ref.watch(globalMapAgenciesProvider);
    final page = ref.watch(globalMapAgenciesPageProvider);
    final stream = ref.watch(emergencyServicesProvider);

    final unmapped = all.where((a) => a.location == null).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CountLine(
          '${all.length} agenc${all.length == 1 ? 'y' : 'ies'}'
          '${unmapped == 0 ? '' : ' ($unmapped without a map location)'}',
        ),
        const Divider(height: 1, color: AppColors.border),
        Expanded(
          child: stream.isLoading && !stream.hasValue
              ? const Center(child: CircularProgressIndicator())
              : stream.hasError && !stream.hasValue
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'Could not load agencies. Check your Firestore '
                        'rules.\n${stream.error}',
                        style: const TextStyle(color: AppColors.error),
                      ),
                    )
                  : page.items.isEmpty
                      ? const Center(child: Text('No agencies.'))
                      : ListView.separated(
                          itemCount: page.items.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            color: AppColors.border,
                          ),
                          itemBuilder: (context, i) {
                            final a = page.items[i];

                            return _AgencyTile(
                              agency: a,
                              selected: a.id == s.selectedAgencyId,
                              onTap: () => vm.selectAgency(a.id),
                            );
                          },
                        ),
        ),
        _PagerFooter<EmergencyServiceModel>(
          page: page,
          noun: 'agency',
          pluralNoun: 'agencies',
          onPrevious: vm.previousPage,
          onNext: vm.nextPage,
        ),
      ],
    );
  }
}

class _AgencyTile extends StatelessWidget {
  final EmergencyServiceModel agency;
  final bool selected;
  final VoidCallback onTap;

  const _AgencyTile({
    required this.agency,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final a = agency;

    return ListTile(
      dense: true,
      selected: selected,
      selectedTileColor: a.type.color.withValues(alpha: 0.08),
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: a.type.color.withValues(alpha: a.isActive ? 0.15 : 0.08),
        child: Icon(
          a.type.icon,
          size: 16,
          color: a.isActive ? a.type.color : AppColors.text2,
        ),
      ),
      title: Text(
        a.name.isEmpty ? a.id : a.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        [
          a.id,
          if (a.address.isNotEmpty) a.address,
          if (a.contactNumber.isNotEmpty) a.contactNumber,
        ].join(' | '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      isThreeLine: true,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _ActiveChip(isActive: a.isActive),
          if (a.location == null) ...[
            const SizedBox(height: 4),
            const Tooltip(
              message: 'No map location saved for this agency',
              child: Icon(
                Icons.location_off_outlined,
                size: 15,
                color: AppColors.text2,
              ),
            ),
          ],
        ],
      ),
      onTap: onTap,
    );
  }
}

class _ActiveChip extends StatelessWidget {
  final bool isActive;

  const _ActiveChip({required this.isActive});

  @override
  Widget build(BuildContext context) {
    final color = isActive ? Colors.green.shade700 : AppColors.text2;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isActive ? 'Active' : 'Inactive',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

// ─── Shared bits ───────────────────────────────────────────────────────────

class _CountLine extends StatelessWidget {
  final String text;

  const _CountLine(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Text(
        text,
        style: const TextStyle(fontSize: 12, color: AppColors.text2),
      ),
    );
  }
}

/// "Showing 1-10 of 34" with Previous / Next, under the table. Hidden when
/// there is nothing to page.
class _PagerFooter<T> extends StatelessWidget {
  final PageSlice<T> page;
  final String noun;
  final String? pluralNoun;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const _PagerFooter({
    required this.page,
    required this.noun,
    required this.onPrevious,
    required this.onNext,
    this.pluralNoun,
  });

  @override
  Widget build(BuildContext context) {
    if (page.totalItems == 0) return const SizedBox.shrink();

    final plural = pluralNoun ?? '${noun}s';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${page.startIndex}-${page.endIndex} of ${page.totalItems} '
              '${page.totalItems == 1 ? noun : plural}'
              '  |  Page ${page.currentPage + 1}/${page.totalPages}',
              style: const TextStyle(fontSize: 12, color: AppColors.text2),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            tooltip: 'Previous page',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.chevron_left),
            onPressed: page.hasPrevious ? onPrevious : null,
          ),
          IconButton(
            tooltip: 'Next page',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.chevron_right),
            onPressed: page.hasNext ? onNext : null,
          ),
        ],
      ),
    );
  }
}
