import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/emergency_service_model.dart';
import '/models/report_model.dart';
import '/models/response_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/providers/admin/global_report_provider.dart';
import '/utils/app_colors.dart';
import 'department_chip.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

Future<void> showRerouteResponsesDialog(BuildContext context) {
  return showAppDialog<void>(
    context: context,
    builder: (_) => const RerouteResponsesDialog(),
  );
}

/// Lists every response no station could be found for (no active station of
/// its service type existed) and lets a Super Admin send each to one by hand.
class RerouteResponsesDialog extends ConsumerStatefulWidget {
  const RerouteResponsesDialog({super.key});

  @override
  ConsumerState<RerouteResponsesDialog> createState() =>
      _RerouteResponsesDialogState();
}

class _RerouteResponsesDialogState
    extends ConsumerState<RerouteResponsesDialog> {
  /// Chosen station id per response id.
  final _chosen = <String, String>{};
  final _busy = <String>{};

  Future<void> _reroute(
    ReportModel report,
    ResponseModel response,
    EmergencyServiceModel station,
  ) async {
    final messenger = ScaffoldMessenger.of(context);

    setState(() => _busy.add(response.responseID));

    try {
      await ref.read(globalReportRepositoryProvider).rerouteResponse(
            report: report,
            response: response,
            station: station,
          );

      messenger.showSnackBar(
        SnackBar(content: Text('Sent to ${station.name}.')),
      );
    } catch (e) {
      debugPrint('[REROUTE] Failed for ${response.responseID}: $e');
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not send this report to the station. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _busy.remove(response.responseID));
    }
  }

  @override
  Widget build(BuildContext context) {
    final reports = ref.watch(unroutedReportsProvider);
    final stations = ref.watch(emergencyServicesProvider).value ??
        const <EmergencyServiceModel>[];

    final count = reports.fold<int>(0, (n, r) => n + r.unroutedResponses.length);

    return AppDialogShell(
      title: 'Reports Waiting for a Station',
      subtitle: 'No active station of these services was available when the '
          'report came in, so no dispatcher can see them yet. Choose a '
          'station for each one.',
      icon: Icons.alt_route,
      iconColor: AppColors.warning,
      badges: [
        DialogStatusBadge(
          label: count == 1 ? '1 waiting' : '$count waiting',
          tone: count == 0 ? DialogTone.success : DialogTone.warning,
        ),
      ],
      actions: [
        DialogButton(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: reports.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'Nothing is waiting. Every report has a station.',
                  style: TextStyle(fontSize: 14.5, color: AppColors.text2),
                ),
              ),
            )
          : Column(
              children: [
                for (final report in reports)
                  for (final response in report.unroutedResponses)
                    _row(report, response, stations),
              ],
            ),
    );
  }

  Widget _row(
    ReportModel report,
    ResponseModel response,
    List<EmergencyServiceModel> allStations,
  ) {
    final candidates = allStations
        .where((s) => s.isActive && s.type == response.serviceType)
        .toList();

    final selectedId = _chosen[response.responseID];
    EmergencyServiceModel? selected;
    for (final s in candidates) {
      if (s.id == selectedId) selected = s;
    }

    final busy = _busy.contains(response.responseID);

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                report.referenceNumber.isEmpty
                    ? report.reportID
                    : report.referenceNumber,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              DepartmentChip(type: response.serviceType),
              if (response.isPrimary)
                const Text(
                  'Main service',
                  style: TextStyle(fontSize: 12, color: AppColors.text2),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            report.description.isEmpty
                ? 'No description was written.'
                : report.description,
            softWrap: true,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.45,
              color: AppColors.text2,
            ),
          ),
          const SizedBox(height: 14),
          if (candidates.isEmpty)
            const DialogCallout(
              tone: DialogTone.warning,
              message: 'There is no active station of this type. Add or '
                  'activate one under Emergency Services first.',
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: selected?.id,
                    hint: const Text('Choose a station'),
                    decoration: const InputDecoration(
                      labelText: 'Station',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (final s in candidates)
                        DropdownMenuItem(
                          value: s.id,
                          child: Text('${s.name} (${s.id})', softWrap: true),
                        ),
                    ],
                    onChanged: busy
                        ? null
                        : (id) => setState(() {
                              if (id != null) _chosen[response.responseID] = id;
                            }),
                  ),
                ),
                const SizedBox(width: 12),
                DialogButton(
                  label: 'Send to This Station',
                  busyLabel: 'Sending…',
                  busy: busy,
                  onPressed: selected == null
                      ? null
                      : () => _reroute(report, response, selected!),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
