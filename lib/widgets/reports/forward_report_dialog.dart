import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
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

/// Lets the primary service's dispatcher add another service to a live
/// incident: pick the department, then the station. Stations of that
/// department are ranked by distance from the incident and the nearest one is
/// pinned at the top as the suggestion (and pre-selected).
class ForwardReportDialog extends ConsumerStatefulWidget {
  final ReportModel report;

  const ForwardReportDialog({super.key, required this.report});

  @override
  ConsumerState<ForwardReportDialog> createState() =>
      _ForwardReportDialogState();
}

class _ForwardReportDialogState extends ConsumerState<ForwardReportDialog> {
  EmergencyType? _service;

  /// The station the dispatcher clicked. Null = follow the suggestion.
  String? _agencyId;

  bool _submitting = false;
  String? _error;

  ReportModel get report => widget.report;

  Future<void> _submit(String agencyId, String agencyName) async {
    final service = _service;
    if (service == null || _submitting) return;

    setState(() {
      _submitting = true;
      _error = null;
    });

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      await ref.read(reportProvider.notifier).forwardReport(
            reportId: report.reportID,
            service: service,
            agencyId: agencyId,
          );

      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Report ${report.referenceNumber} was forwarded to $agencyName '
            '(${service.label}).',
          ),
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return;

      setState(() {
        _submitting = false;
        _error = switch (e.code) {
          'already-exists' => e.message ?? 'That service is already part of this report.',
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
  /// known location) and the one currently chosen. Null while loading.
  ({
    List<StationCandidate> ranked,
    String? suggestedId,
    StationCandidate? chosen,
  })? _stationsFor(EmergencyType service) {
    final all = ref.watch(emergencyServicesProvider).value;

    if (all == null) return null;

    final ranked = rankStationsByDistance(
      origin: report.location,
      stations: all,
      type: service,
    );

    // The nearest station is the suggestion, and the default choice.
    // Stations without a location can't be ranked, so never suggested.
    final suggestedId = ranked.isNotEmpty && ranked.first.hasDistance
        ? ranked.first.station.id
        : null;
    final chosenId = _agencyId ?? suggestedId;

    return (
      ranked: ranked,
      suggestedId: suggestedId,
      chosen: ranked.where((c) => c.station.id == chosenId).firstOrNull,
    );
  }

  @override
  Widget build(BuildContext context) {
    // The forwarding service: the dispatcher's own department.
    final ownService = ref.watch(
      currentDispatcherProvider.select((d) => d?.department),
    );

    final targets = [
      for (final type in EmergencyType.values)
        if (type != ownService) type,
    ];

    final selected = _service;
    final stationInfo = selected == null ? null : _stationsFor(selected);
    final chosen = stationInfo?.chosen;

    return AppDialogShell(
      title: 'Forward to Another Department',
      subtitle: 'Bring another service into this incident, for example the '
          'police or the fire station.',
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
          label: chosen == null
              ? 'Forward Report'
              : 'Forward to ${chosen.station.name}',
          busyLabel: 'Forwarding…',
          icon: Icons.forward_to_inbox_outlined,
          busy: _submitting,
          onPressed: chosen == null
              ? null
              : () => _submit(chosen.station.id, chosen.station.name),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Step 1: Which department should help?',
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final type in targets)
                  _DepartmentChoice(
                    type: type,
                    selected: selected == type,
                    // Already on the report (as a secondary, or forwarded
                    // before): can't be added twice.
                    involved: report.involvedServices.contains(type),
                    onTap: _submitting
                        ? null
                        : () => setState(() {
                              _service = type;
                              _agencyId = null;
                              _error = null;
                            }),
                  ),
              ],
            ),
          ),
          DialogSection(
            title: 'Step 2: Which station should receive it?',
            description: selected == null
                ? null
                : 'Stations are listed from nearest to farthest from the '
                    'incident.',
            child: selected == null
                ? const Text(
                    'Choose a department above to see its stations.',
                    style: TextStyle(fontSize: 14, color: AppColors.text2),
                  )
                : _buildStations(selected, stationInfo),
          ),
        ],
      ),
    );
  }

  Widget _buildStations(
    EmergencyType service,
    ({
      List<StationCandidate> ranked,
      String? suggestedId,
      StationCandidate? chosen,
    })? info,
  ) {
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
        message: 'There is no active ${service.label.toLowerCase()} station '
            'to forward to. Please ask a Super Admin to add or activate one.',
      );
    }

    final chosenId = info.chosen?.station.id;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final c in info.ranked)
          _StationTile(
            candidate: c,
            isSuggested: c.station.id == info.suggestedId,
            selected: c.station.id == chosenId,
            onTap: _submitting
                ? null
                : () => setState(() {
                      _agencyId = c.station.id;
                      _error = null;
                    }),
          ),
        if (_error != null) ...[
          const SizedBox(height: 4),
          DialogCallout(tone: DialogTone.danger, message: _error!),
        ],
      ],
    );
  }
}

class _DepartmentChoice extends StatelessWidget {
  final EmergencyType type;
  final bool selected;
  final bool involved;
  final VoidCallback? onTap;

  const _DepartmentChoice({
    required this.type,
    required this.selected,
    required this.involved,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: involved ? '${type.label} is already part of this report.' : '',
      child: ChoiceChip(
        avatar: Icon(
          type.icon,
          size: 16,
          color: involved ? AppColors.text3 : type.color,
        ),
        label: Text(
          involved ? '${type.label} (already on this report)' : type.label,
        ),
        selected: selected,
        onSelected: involved || onTap == null ? null : (_) => onTap!(),
        selectedColor: AppColors.activeBg,
        showCheckmark: false,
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
  final VoidCallback? onTap;

  const _StationTile({
    required this.candidate,
    required this.isSuggested,
    required this.selected,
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
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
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
