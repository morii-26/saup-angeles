import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/models/forward_report_result.dart';
import '/models/report_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/auth_provider.dart';
import '/utils/admin/department_style.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/utils/station_distance.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Opens the Forward Report dialog for [report].
Future<void> showForwardReportDialog(BuildContext context, ReportModel report) {
  return showAppDialog<void>(
    context: context,
    // A forward is a deliberate, hard-to-undo action: no accidental dismissal
    // by clicking the backdrop.
    barrierDismissible: false,
    builder: (_) => ForwardReportDialog(report: report),
  );
}

/// Lets a dispatcher bring more responders into a live incident: tick the
/// departments (as many as needed, e.g. Medical AND Police at once), then pick
/// a station for each. Ticking the dispatcher's OWN department asks other
/// stations of it for help (several can be picked); every other department
/// takes one station and is added to the incident (primary service only).
/// Stations are ranked by distance from the incident and the nearest one is
/// pinned at the top as the suggestion (and pre-selected). Everything goes to
/// the `forwardReport` Cloud Function in ONE call: all or nothing.
class ForwardReportDialog extends ConsumerStatefulWidget {
  final ReportModel report;

  const ForwardReportDialog({super.key, required this.report});

  @override
  ConsumerState<ForwardReportDialog> createState() =>
      _ForwardReportDialogState();
}

/// The stations of one service, nearest first, with the suggestion and the
/// ones currently chosen.
typedef _StationInfo = ({
  List<StationCandidate> ranked,
  String? suggestedId,
  List<StationCandidate> chosen,
});

class _ForwardReportDialogState extends ConsumerState<ForwardReportDialog> {
  /// The departments ticked in step 1.
  final Set<EmergencyType> _services = {};

  /// The stations the dispatcher ticked, per department. A department with
  /// no entry follows the suggestion.
  final Map<EmergencyType, Set<String>> _agencyIds = {};

  bool _submitting = false;
  String? _error;

  ReportModel get report => widget.report;

  /// Stations that must not be offered: the dispatcher's own, and any that
  /// already has a response on this incident.
  Set<String> _excludedStations(String ownStationId) => {
        if (ownStationId.isNotEmpty) ownStationId,
        for (final entry in report.serviceStatusEntries)
          if (entry.serviceID.isNotEmpty) entry.serviceID,
      };

  Future<void> _submit(List<(EmergencyType, StationCandidate)> chosen) async {
    if (chosen.isEmpty || _submitting) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      await ref.read(reportProvider.notifier).forwardReport(
            reportId: report.reportID,
            targets: [
              for (final (service, candidate) in chosen)
                ForwardTarget(service: service, agencyId: candidate.station.id),
            ],
          );

      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Report ${report.referenceNumber} was forwarded to '
            '${chosen.map((c) => '${c.$2.station.name} (${c.$1.label})').join(', ')}.',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;

      setState(() {
        _submitting = false;
        _error = switch (e.code) {
          'already-exists' => e.message ?? 'That station is already part of this report.',
          'permission-denied' =>
            e.message ?? 'Only the main service on this report can forward it.',
          'failed-precondition' =>
            e.message ?? 'This report can no longer be forwarded.',
          'not-found' => 'This report no longer exists.',
          'invalid-argument' => e.message ?? 'Please check your choices and try again.',
          _ => 'The report could not be forwarded. Please try again.',
        };
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _submitting = false;
        _error = 'The report could not be forwarded. Please try again.';
      });
    }
  }

  /// Stations of [service] nearest-first, the suggested one (nearest with a
  /// known location) and the ones currently chosen. Null while loading.
  _StationInfo? _stationsFor(EmergencyType service, Set<String> excluded) {
    final all = ref.watch(emergencyServicesProvider).value;

    if (all == null) return null;

    final ranked = rankStationsByDistance(
      origin: report.location,
      stations: all,
      type: service,
      excludeIds: excluded,
    );

    // The nearest station is the suggestion, and the default choice.
    // Stations without a location can't be ranked, so never suggested.
    final suggestedId = ranked.isNotEmpty && ranked.first.hasDistance
        ? ranked.first.station.id
        : null;
    final chosenIds =
        _agencyIds[service] ?? {if (suggestedId != null) suggestedId};

    return (
      ranked: ranked,
      suggestedId: suggestedId,
      chosen: [for (final c in ranked) if (chosenIds.contains(c.station.id)) c],
    );
  }

  /// Ticks or unticks a department in step 1.
  void _toggleService(EmergencyType type) {
    setState(() {
      _error = null;

      if (!_services.remove(type)) {
        _services.add(type);
      }

      // A department that was unticked starts from the suggestion again.
      _agencyIds.remove(type);
    });
  }

  /// Picks [id] for [service]. Several stations can be ticked for the
  /// dispatcher's own department; any other department takes exactly one (a
  /// service is added to an incident once).
  void _toggleStation(
    EmergencyType service,
    String id, {
    required bool multi,
    required Set<String> current,
  }) {
    setState(() {
      _error = null;

      if (!multi) {
        _agencyIds[service] = {id};
        return;
      }

      final next = {...current};
      if (!next.remove(id)) next.add(id);
      _agencyIds[service] = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The forwarding service: the dispatcher's own department and station.
    final ownService = ref.watch(
      currentDispatcherProvider.select((d) => d?.department),
    );
    final ownStationId = ref.watch(
      currentDispatcherProvider.select((d) => d?.assignedAgencyID ?? ''),
    );

    // Only the incident's primary service can add OTHER departments. A
    // station that is plainly a secondary one (its department is not the
    // incident's) can only ask stations of its own department for help.
    final own = report.response;
    final canAddDepartments = own == null ||
        own.isPrimary ||
        ownService == report.emergencyType;

    final excluded = _excludedStations(ownStationId);

    final selectedServices = [
      for (final type in EmergencyType.values)
        if (_services.contains(type)) type,
    ];
    final infos = {
      for (final type in selectedServices) type: _stationsFor(type, excluded),
    };

    // Every ticked department needs at least one station.
    final ready = selectedServices.isNotEmpty &&
        selectedServices.every((t) => (infos[t]?.chosen ?? const []).isNotEmpty);

    final chosen = [
      for (final type in selectedServices)
        for (final c in infos[type]?.chosen ?? const <StationCandidate>[])
          (type, c),
    ];

    final submitLabel = !ready
        ? 'Forward Report'
        : chosen.length == 1
            ? 'Forward to ${chosen.first.$2.station.name}'
            : 'Forward to ${chosen.length} stations';

    return AppDialogShell(
      title: 'Forward to Another Department',
      subtitle: 'Bring one or more services into this incident, or ask '
          'another station of your own department for help.',
      referenceNumber: report.referenceNumber,
      icon: Icons.forward_to_inbox_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !_submitting,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: submitLabel,
          busyLabel: 'Forwarding…',
          icon: Icons.forward_to_inbox_outlined,
          busy: _submitting,
          onPressed: ready ? () => _submit(chosen) : null,
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Step 1: Which departments should help?',
            description: 'Select as many as you need, for example both '
                'Medical and Police.',
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final type in EmergencyType.values)
                  if (type == ownService || canAddDepartments)
                    _DepartmentChoice(
                      type: type,
                      // Your own department: another station of it.
                      sameDepartment: type == ownService,
                      selected: _services.contains(type),
                      // Already on the report (as a secondary, or forwarded
                      // before): can't be added twice. Your own department
                      // is always open, since other stations of it may be
                      // free.
                      involved: type != ownService &&
                          report.involvedServices.contains(type),
                      onTap: _submitting ? null : () => _toggleService(type),
                    ),
              ],
            ),
          ),
          DialogSection(
            title: selectedServices.length > 1
                ? 'Step 2: Which station should receive it, for each?'
                : 'Step 2: Which station should receive it?',
            description: selectedServices.isEmpty
                ? null
                : 'Stations are listed from nearest to farthest from the '
                    'incident.',
            child: selectedServices.isEmpty
                ? const Text(
                    'Choose at least one department above to see its '
                    'stations.',
                    style: TextStyle(fontSize: 14, color: AppColors.text2),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final type in selectedServices)
                        _buildServiceBlock(
                          type,
                          infos[type],
                          multi: type == ownService,
                          showHeader: selectedServices.length > 1 ||
                              type == ownService,
                        ),
                      if (_error != null) ...[
                        const SizedBox(height: 4),
                        DialogCallout(
                          tone: DialogTone.danger,
                          message: _error!,
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// One ticked department: a heading and its stations to choose from.
  Widget _buildServiceBlock(
    EmergencyType service,
    _StationInfo? info, {
    required bool multi,
    required bool showHeader,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showHeader)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(service.icon, size: 16, color: service.color),
                  const SizedBox(width: 8),
                  Text(
                    multi
                        ? 'Other ${service.label} stations (select one or more)'
                        : '${service.label} station',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text1,
                    ),
                  ),
                ],
              ),
            ),
          _buildStations(service, info, multi: multi),
        ],
      ),
    );
  }

  Widget _buildStations(
    EmergencyType service,
    _StationInfo? info, {
    required bool multi,
  }) {
    final stations = ref.watch(emergencyServicesProvider);

    if (stations.hasError && info == null) {
      return const DialogCallout(
        tone: DialogTone.danger,
        message: 'The stations could not be loaded. Close this window and '
            'try again.',
      );
    }

    if (info == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }

    if (info.ranked.isEmpty) {
      return DialogCallout(
        tone: DialogTone.warning,
        message: multi
            ? 'There is no other active ${service.label.toLowerCase()} '
                'station to forward to. Every other one is already on this '
                'report, or none has been added yet.'
            : 'There is no active ${service.label.toLowerCase()} station '
                'to forward to. Please ask a Super Admin to add or activate '
                'one, or untick this department.',
      );
    }

    final chosenIds = {for (final c in info.chosen) c.station.id};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final c in info.ranked)
          _StationTile(
            candidate: c,
            isSuggested: c.station.id == info.suggestedId,
            selected: chosenIds.contains(c.station.id),
            multi: multi,
            onTap: _submitting
                ? null
                : () => _toggleStation(
                      service,
                      c.station.id,
                      multi: multi,
                      current: chosenIds,
                    ),
          ),
      ],
    );
  }
}

class _DepartmentChoice extends StatelessWidget {
  final EmergencyType type;
  final bool selected;
  final bool involved;

  /// The dispatcher's own department: forwards to another of its stations.
  final bool sameDepartment;
  final VoidCallback? onTap;

  const _DepartmentChoice({
    required this.type,
    required this.selected,
    required this.involved,
    this.sameDepartment = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // A FilterChip, not a ChoiceChip: several departments can be ticked.
    return Tooltip(
      message: involved ? '${type.label} is already part of this report.' : '',
      child: FilterChip(
        avatar: Icon(
          type.icon,
          size: 16,
          color: involved ? AppColors.text3 : type.color,
        ),
        label: Text(
          involved
              ? '${type.label} (already on this report)'
              : sameDepartment
                  ? 'Another ${type.label} station'
                  : type.label,
        ),
        selected: selected,
        onSelected: involved || onTap == null ? null : (_) => onTap!(),
        selectedColor: AppColors.activeBg,
        showCheckmark: true,
        checkmarkColor: AppColors.active,
        side: BorderSide(
          color: selected ? AppColors.active : AppColors.border,
        ),
      ),
    );
  }
}

class _StationTile extends StatelessWidget {
  final StationCandidate candidate;
  final bool isSuggested;
  final bool selected;

  /// Several stations can be ticked (checkbox) instead of one (radio).
  final bool multi;
  final VoidCallback? onTap;

  const _StationTile({
    required this.candidate,
    required this.isSuggested,
    required this.selected,
    this.multi = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final station = candidate.station;
    final distance = candidate.distanceMeters;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            // The suggestion is tinted even when another station is picked,
            // so it stays easy to find.
            color: selected
                ? AppColors.activeBg
                : (isSuggested ? AppColors.successBg : Colors.white),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? AppColors.active
                  : (isSuggested
                      ? AppColors.success.withValues(alpha: 0.5)
                      : AppColors.border),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                multi
                    ? (selected
                        ? Icons.check_box
                        : Icons.check_box_outline_blank)
                    : (selected
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked),
                size: 18,
                color: selected ? AppColors.active : AppColors.text3,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          station.name,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.text1,
                          ),
                        ),
                        if (isSuggested) const _NearestBadge(),
                      ],
                    ),
                    if (station.address.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          station.address,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 13,
                            height: 1.35,
                            color: AppColors.text2,
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        station.contactNumber.isEmpty
                            ? station.id
                            : '${station.id}  ·  ${station.contactNumber}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.text3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                distance == null ? 'Location not set' : '${formatDistance(distance)} away',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: distance == null ? AppColors.text3 : AppColors.text1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NearestBadge extends StatelessWidget {
  const _NearestBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.success,
        borderRadius: BorderRadius.circular(999),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.near_me, size: 11, color: Colors.white),
          SizedBox(width: 4),
          Text(
            'Nearest',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }
}
