import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/admin/discovered_station.dart';
import '/providers/admin/station_discovery_provider.dart';
import '/state/admin/station_discovery_state.dart';
import '/utils/admin/department_style.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/department_chip.dart';
import '/widgets/common/app_dialog.dart';
import '/viewmodels/admin/station_discovery_viewmodel.dart';
import '/widgets/common/dialog_kit.dart';

/// Search Google Places for Angeles City emergency stations, review them,
/// and import the ones the Super Admin picks. Nothing is saved until the
/// Import button is pressed.
Future<void> showStationDiscoveryDialog(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const StationDiscoveryDialog(),
  );
}

class StationDiscoveryDialog extends ConsumerWidget {
  const StationDiscoveryDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(stationDiscoveryProvider);
    final vm = ref.read(stationDiscoveryProvider.notifier);
    final selected = state.selectedRows.length;
    final bodyHeight =
        (MediaQuery.sizeOf(context).height * 0.9 - 220).clamp(360.0, 640.0);

    return AppDialogShell(
      title: 'Discover Emergency Stations',
      subtitle: 'Finds fire, police and medical & rescue facilities in Angeles City '
          'through Google Places. Review them, then import the ones you want.',
      icon: Icons.travel_explore_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.extraWide,
      scrollBody: false,
      closeEnabled: !state.isBusy,
      actions: [
        DialogButton.quiet(
          label: state.lastImport == null ? 'Cancel' : 'Close',
          onPressed: state.isBusy ? null : () => Navigator.of(context).pop(),
        ),
        if (state.hasDiscovered)
          DialogButton(
            label: selected == 0 ? 'Import' : 'Import $selected selected',
            busyLabel: 'Importing…',
            busy: state.isImporting,
            onPressed: () {
              if (selected == 0 || state.isBusy) return;
              vm.importSelected();
            },
          ),
      ],
      child: SizedBox(
        height: bodyHeight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (state.errorMessage != null) ...[
              DialogCallout(
                tone: DialogTone.danger,
                title: 'Something went wrong',
                message: state.errorMessage!,
              ),
              const SizedBox(height: 12),
            ],
            Expanded(child: _body(context, ref, state)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, StationDiscoveryState s) {
    if (s.isDiscovering) return const _Searching();

    if (!s.hasDiscovered) return const _Intro();

    return _Review(state: s);
  }
}

// ─── Before / during the search ─────────────────────────────────────────────

class _Intro extends ConsumerWidget {
  const _Intro();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.travel_explore_outlined,
                size: 48, color: AppColors.slateMuted),
            const SizedBox(height: 16),
            const Text(
              'Search Google for stations in Angeles City',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'This looks for fire stations, police stations and hospitals '
              'inside the Angeles City boundary and marks the ones already in '
              'your list. Nothing is saved until you choose stations and '
              'press Import. Each search uses Google Places API quota, so '
              'run it when you need it.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.text2, height: 1.4),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: ref.read(stationDiscoveryProvider.notifier).discover,
              icon: const Icon(Icons.search, size: 18),
              label: const Text('Search Google Places'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brand,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Searching extends StatelessWidget {
  const _Searching();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircularProgressIndicator(),
          SizedBox(height: 16),
          Text('Searching Google Places…',
              style: TextStyle(fontWeight: FontWeight.w600)),
          SizedBox(height: 4),
          Text('This can take up to a minute.',
              style: TextStyle(color: AppColors.text2)),
        ],
      ),
    );
  }
}

// ─── Review ────────────────────────────────────────────────────────────────

class _Review extends ConsumerWidget {
  final StationDiscoveryState state;

  const _Review({required this.state});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.read(stationDiscoveryProvider.notifier);
    final visible = state.visibleRows;
    final open = visible.where((r) => !r.isDone).toList();
    final allSelected = open.isNotEmpty && open.every((r) => r.selected);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Summary(state: state),
        const SizedBox(height: 12),
        if (state.lastImport != null) ...[
          _ImportSummary(result: state.lastImport!),
          const SizedBox(height: 12),
        ],
        Wrap(
          spacing: 12,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 260,
              child: TextField(
                onChanged: vm.setQuery,
                decoration: const InputDecoration(
                  hintText: 'Search name or address',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            SizedBox(
              width: 150,
              child: DropdownButtonFormField<EmergencyType?>(
                initialValue: state.typeFilter,
                isDense: true,
                decoration: const InputDecoration(
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All types')),
                  for (final t in EmergencyType.values)
                    DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                onChanged: vm.setTypeFilter,
              ),
            ),
            SegmentedButton<DiscoveryStatusFilter>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: DiscoveryStatusFilter.actionable,
                  label: Text('New (${state.newCount})'),
                ),
                ButtonSegment(
                  value: DiscoveryStatusFilter.existing,
                  label: Text('Already added (${state.existingCount})'),
                ),
                ButtonSegment(
                  value: DiscoveryStatusFilter.all,
                  label: Text('All (${state.rows.length})'),
                ),
              ],
              selected: {state.statusFilter},
              onSelectionChanged: (v) => vm.setStatusFilter(v.first),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Switch(
                  value: state.importAsActive,
                  onChanged: state.isBusy ? null : vm.setImportAsActive,
                ),
                const SizedBox(width: 6),
                const Tooltip(
                  message: 'Off (recommended): new stations stay inactive '
                      'until you add a contact number and a dispatcher, so '
                      'no report is sent to a station nobody monitors.',
                  child: Text('Import new stations as active'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Checkbox(
              value: allSelected,
              onChanged: open.isEmpty || state.isBusy
                  ? null
                  : (v) => vm.setAllVisible(v ?? false),
            ),
            Text(
              open.isEmpty
                  ? 'Nothing to select'
                  : 'Select all shown (${open.length})',
              style: const TextStyle(color: AppColors.text2),
            ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: visible.isEmpty
              ? const Center(
                  child: Text('No stations match these filters.',
                      style: TextStyle(color: AppColors.text2)),
                )
              : ListView.separated(
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) => _StationRow(
                    key: ValueKey(visible[i].station.placeId),
                    row: visible[i],
                    disabled: state.isBusy,
                  ),
                ),
        ),
      ],
    );
  }
}

class _Summary extends StatelessWidget {
  final StationDiscoveryState state;

  const _Summary({required this.state});

  @override
  Widget build(BuildContext context) {
    final s = state.stats;
    final skipped =
        s.droppedClosed + s.droppedOutsideBounds + s.droppedUnrecognised;
    final detail = skipped == 0
        ? ''
        : ' · $skipped results left out (outside Angeles City: '
            '${s.droppedOutsideBounds}, not an emergency service: '
            '${s.droppedUnrecognised}, permanently closed: '
            '${s.droppedClosed})';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${state.rows.length} stations found · ${state.newCount} new · '
          '${state.existingCount} already in your list',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          '${s.requests} Google requests$detail',
          style: const TextStyle(fontSize: 12, color: AppColors.text2),
        ),
        if (state.warnings.isNotEmpty) ...[
          const SizedBox(height: 8),
          DialogCallout(
            tone: DialogTone.warning,
            title: 'The list may be incomplete',
            message: '${state.warnings.length} search step(s) failed. '
                'You can still import what was found, or run the search '
                'again later.',
          ),
        ],
      ],
    );
  }
}

class _ImportSummary extends StatelessWidget {
  final StationImportResult result;

  const _ImportSummary({required this.result});

  @override
  Widget build(BuildContext context) {
    final failed = result.count(ImportStatus.failed);
    final notes = <String>[];

    for (final o in result.outcomes) {
      if (o.message.isEmpty) continue;

      notes.add(o.stationId.isEmpty ? o.message : '${o.stationId}: ${o.message}');
    }

    final shown = notes.take(4).join('\n');
    final extra = notes.isEmpty ? '' : '\n$shown';

    return DialogCallout(
      tone: failed > 0 ? DialogTone.warning : DialogTone.success,
      title: 'Import finished',
      message: '${result.count(ImportStatus.created)} created · '
          '${result.count(ImportStatus.linked)} linked · '
          '${result.count(ImportStatus.skipped)} skipped · '
          '$failed failed$extra',
    );
  }
}

// ─── One row ───────────────────────────────────────────────────────────────

class _StationRow extends ConsumerWidget {
  final DiscoveryRow row;
  final bool disabled;

  const _StationRow({super.key, required this.row, required this.disabled});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.read(stationDiscoveryProvider.notifier);
    final s = row.station;
    final match = s.match;
    final locked = disabled || row.isDone;

    return Opacity(
      opacity: row.isDone ? 0.6 : 1,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: row.selected,
              onChanged: locked ? null : (v) => vm.toggle(s.placeId, v ?? false),
            ),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.name,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    s.address.isEmpty ? 'No address' : s.address,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5, color: AppColors.text2),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 12,
                    runSpacing: 2,
                    children: [
                      _Meta(
                        icon: Icons.phone_outlined,
                        text: s.contactNumber.isNotEmpty
                            ? s.contactNumber
                            : (s.phoneRaw.isNotEmpty
                                ? '${s.phoneRaw} (unusable)'
                                : 'No phone'),
                        warn: s.contactNumber.isEmpty,
                      ),
                      _Meta(
                        icon: Icons.place_outlined,
                        text: '${s.latitude.toStringAsFixed(5)}, '
                            '${s.longitude.toStringAsFixed(5)}',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 150, child: _typeCell(vm, locked)),
            const SizedBox(width: 12),
            SizedBox(
              width: 250,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _statusPill(),
                  if (match != null && !row.isDone) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${match.stationId} · ${match.stationName}\n'
                      '${match.explanation}',
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.text2, height: 1.3),
                    ),
                    const SizedBox(height: 6),
                    _actionPicker(vm, locked),
                  ],
                  if (row.isDone && row.outcome!.message.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(row.outcome!.message,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.text2)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The department. Editable for a new station; fixed when linking to an
  /// existing one (its type never changes).
  Widget _typeCell(StationDiscoveryViewModel vm, bool locked) {
    final linking = row.action == ImportAction.link;

    if (linking || row.isDone) {
      return Align(
        alignment: Alignment.centerLeft,
        child: DepartmentChip(
          type: linking ? row.station.inferredType : row.type,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButton<EmergencyType>(
          value: row.type,
          isDense: true,
          isExpanded: true,
          onChanged: locked
              ? null
              : (t) {
                  if (t != null) vm.setType(row.station.placeId, t);
                },
          items: [
            for (final t in EmergencyType.values)
              DropdownMenuItem(
                value: t,
                child: Row(
                  children: [
                    Icon(t.icon, size: 16, color: t.color),
                    const SizedBox(width: 6),
                    Text(t.label),
                  ],
                ),
              ),
          ],
        ),
        if (row.station.confidence != ClassificationConfidence.high)
          Tooltip(
            message: row.station.reason,
            child: Text(
              row.station.confidence == ClassificationConfidence.low
                  ? 'Check department'
                  : 'From Google category',
              style: TextStyle(
                fontSize: 11.5,
                color: row.station.confidence == ClassificationConfidence.low
                    ? AppColors.warning
                    : AppColors.text2,
              ),
            ),
          ),
      ],
    );
  }

  Widget _statusPill() {
    if (row.isDone) {
      final o = row.outcome!;

      return switch (o.status) {
        ImportStatus.created =>
          _Pill('Created as ${o.stationId}', AppColors.success, AppColors.successBg,
              Icons.check_circle_outline),
        ImportStatus.linked =>
          _Pill('Linked to ${o.stationId}', AppColors.success, AppColors.successBg,
              Icons.link),
        _ => _Pill('Skipped', AppColors.text2, AppColors.rowHover,
            Icons.remove_circle_outline),
      };
    }

    final outcome = row.outcome;

    if (outcome != null && outcome.status == ImportStatus.failed) {
      return _Pill(outcome.message, AppColors.error, AppColors.urgentBg,
          Icons.error_outline);
    }

    final match = row.station.match;

    if (match == null) {
      return Wrap(spacing: 6, runSpacing: 4, children: [
        const _Pill('New', AppColors.active, AppColors.activeBg,
            Icons.add_circle_outline),
        if (!row.station.addressMentionsAngeles)
          const Tooltip(
            message: 'The address does not mention Angeles. It may belong to '
                'a neighbouring town. Check the address before importing.',
            child: _Pill('Verify address', AppColors.warning,
                AppColors.warningBg, Icons.warning_amber_rounded),
          ),
      ]);
    }

    return match.strength == MatchStrength.possible
        ? const _Pill('Possible duplicate', AppColors.warning,
            AppColors.warningBg, Icons.warning_amber_rounded)
        : const _Pill('Already added', AppColors.success, AppColors.successBg,
            Icons.check_circle_outline);
  }

  Widget _actionPicker(StationDiscoveryViewModel vm, bool locked) {
    final match = row.station.match!;
    final id = match.stationId;

    return DropdownButton<ImportAction>(
      value: row.action,
      isDense: true,
      isExpanded: true,
      onChanged: locked
          ? null
          : (a) {
              if (a != null) vm.setAction(row.station.placeId, a);
            },
      items: [
        DropdownMenuItem(
          value: ImportAction.link,
          child: Text('Link Google data to $id',
              overflow: TextOverflow.ellipsis),
        ),
        const DropdownMenuItem(
          value: ImportAction.create,
          child: Text('Import as a new station',
              overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}

class _Meta extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool warn;

  const _Meta({required this.icon, required this.text, this.warn = false});

  @override
  Widget build(BuildContext context) {
    final color = warn ? AppColors.warning : AppColors.text2;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(text, style: TextStyle(fontSize: 12, color: color)),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final Color color;
  final Color background;
  final IconData icon;

  const _Pill(this.label, this.color, this.background, this.icon);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
