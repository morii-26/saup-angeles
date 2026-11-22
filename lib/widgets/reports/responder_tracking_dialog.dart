import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/report_status.dart';
import '/models/report_model.dart';
import '/models/responder_location_model.dart';
import '/models/responder_model.dart';
import '/providers/responder_location_provider.dart';
import '/providers/responder_provider.dart';
import '/utils/app_colors.dart';
import '/utils/responder_tracking.dart';
import '/viewmodels/reports_viewmodel.dart';
import 'eta_card.dart';
import 'responder_tracking_map.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Opens the live tracking dialog for a report. Offer this only for reports
/// where [ReportModel.isResponderTrackable] is true (the table and detail
/// dialog do); the dialog still degrades gracefully if the report stops
/// being trackable while it is open.
Future<void> showResponderTrackingDialog(
  BuildContext context,
  String reportID,
) {
  // A standard modal dialog: dark barrier, dashboard blocked, movable by its
  // header (see showAppDialog).
  return showAppDialog<void>(
    context: context,
    builder: (_) => ResponderTrackingDialog(reportID: reportID),
  );
}

/// Opens the live tracking map full screen, on top of the Track Responder
/// dialog. It watches the same live report and responder position, so the
/// pins keep moving and the ETA keeps counting while it is open, and
/// [initialCamera] makes it open on the view the small map was showing.
/// "Exit Full Screen" (or Esc) returns to the Track Responder dialog.
Future<void> showResponderTrackingFullMap(
  BuildContext context, {
  required String reportID,
  CameraPosition? initialCamera,
}) {
  return showAppDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (_) => _ResponderFullMapDialog(
      reportID: reportID,
      initialCamera: initialCamera,
    ),
  );
}

/// Who was sent, where they are right now, and how long until they arrive.
///
/// Takes a reportID (not a ReportModel snapshot) and watches the live
/// report, like ReportDetailDialog: when the status moves dispatched ->
/// onScene the card switches to "On scene", and when the report is resolved
/// the Realtime Database listener is dropped.
class ResponderTrackingDialog extends ConsumerWidget {
  final String reportID;

  const ResponderTrackingDialog({super.key, required this.reportID});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(reportByIdProvider(reportID));

    if (report == null) {
      return AppDialogShell(
        title: 'Report Not Available',
        size: AppDialogSize.compact,
        icon: Icons.info_outline,
        iconColor: AppColors.text2,
        actions: [
          DialogButton(
            label: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
        child: const Text(
          'This report is no longer available. It may have been removed.',
          softWrap: true,
          style: TextStyle(fontSize: 14.5, height: 1.5),
        ),
      );
    }

    final responderID = report.assignedTo;
    final trackable = report.isResponderTrackable;
    final incident = LatLng(report.currentLocation.latitude, report.currentLocation.longitude);

    // Responder profile (Firestore).
    final responder = ref.watch(responderByIdProvider(responderID)).value;
    final storedName = responder?.fullName.trim() ?? '';
    final displayName =
        storedName.isNotEmpty ? storedName : report.assignedResponderName.trim();

    // Live position (Realtime Database). Watched only while the report is
    // trackable, so the listener is dropped once it is resolved.
    final location = trackable
        ? ref.watch(
            responderLocationProvider((
              reportID: report.reportID,
              responderID: responderID,
            )),
          )
        : null;

    return AppDialogShell(
      title: 'Track Responder',
      subtitle: 'See who was sent and how close they are to the incident.',
      referenceNumber: report.referenceNumber,
      icon: Icons.person_pin_circle_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      actions: [
        DialogButton(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
      child: DialogSections(
        children: [
          if (responder != null || displayName.isNotEmpty)
            DialogSection(
              title: 'Who Was Sent',
              icon: Icons.support_agent,
              child: _ResponderCard(
                responder: responder,
                fallbackName: displayName,
              ),
            ),
          DialogSection(
            title: 'Where the Responder Is Now',
            icon: Icons.my_location,
            child: location == null
                ? _Notice(
                    icon: Icons.info_outline,
                    color: AppColors.text2,
                    title: _inactiveTitle(report),
                  )
                : _buildLocation(
                    context: context,
                    report: report,
                    incident: incident,
                    location: location,
                    responderName: displayName,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildLocation({
    required BuildContext context,
    required ReportModel report,
    required LatLng incident,
    required AsyncValue<ResponderLocationModel?> location,
    required String responderName,
  }) {
    final position = location.value;

    // A position (even one that later errored) is shown; EtaCard marks it
    // stale when it stops updating.
    if (position != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EtaCard(
            responder: position,
            incident: incident,
            isOnScene: report.status == ReportStatus.onScene,
          ),
          const SizedBox(height: 12),
          ResponderTrackingMap(
            report: report,
            responder: LatLng(position.latitude, position.longitude),
            responderLabel: responderName.isEmpty ? 'Responder' : responderName,
            onToggleFullScreen: (camera) => showResponderTrackingFullMap(
              context,
              reportID: report.reportID,
              initialCamera: camera,
            ),
          ),
        ],
      );
    }

    // The listener failed (for example denied by the database rules).
    if (location.hasError) {
      final tracking = ResponderTracking.from(
        location: location,
        incident: incident,
      );

      return _Notice(
        icon: Icons.signal_wifi_off_outlined,
        color: AppColors.error,
        title: tracking.statusLabel,
        message: tracking.unavailableHint,
      );
    }

    if (location.isLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text(
              'Connecting…',
              style: TextStyle(fontSize: 14, color: AppColors.text2),
            ),
          ],
        ),
      );
    }

    // Connected, but responderLocations/{reportID}/{responderID} does not exist: the
    // responder's app is not sharing a position.
    return const _Notice(
      icon: Icons.location_off_outlined,
      color: AppColors.text2,
      title: 'The responder is not sharing their location',
      message: 'This page updates by itself as soon as the responder starts '
          'sharing their location.',
    );
  }

  static String _inactiveTitle(ReportModel report) {
    if (report.assignedTo.isEmpty) {
      return 'No responder is assigned to this report yet.';
    }

    if (report.status == ReportStatus.resolved) {
      return 'This incident is resolved, so live tracking has ended.';
    }

    return 'Live tracking is available while a responder is dispatched or '
        'on scene.';
  }
}

/// The full-screen copy of the tracking map. Takes a reportID, like the
/// dialog under it, so it follows the live report: if the report is resolved
/// (or the responder stops sharing) while it is open it says so instead of
/// freezing on a stale pin.
class _ResponderFullMapDialog extends ConsumerWidget {
  final String reportID;
  final CameraPosition? initialCamera;

  const _ResponderFullMapDialog({
    required this.reportID,
    required this.initialCamera,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(reportByIdProvider(reportID));

    ResponderLocationModel? position;
    var name = '';

    // Same listener as the dialog underneath (the provider is keyed by
    // report + responder), so this adds no second database connection.
    if (report != null && report.isResponderTrackable) {
      position = ref
          .watch(
            responderLocationProvider((
              reportID: report.reportID,
              responderID: report.assignedTo,
            )),
          )
          .value;

      final stored =
          ref.watch(responderByIdProvider(report.assignedTo)).value?.fullName;
      final storedName = stored?.trim() ?? '';
      name = storedName.isNotEmpty ? storedName : report.assignedResponderName.trim();
    }

    if (report == null || position == null) {
      return Dialog.fullscreen(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.location_off_outlined,
                  size: 32, color: AppColors.text2),
              const SizedBox(height: 12),
              const Text(
                'Live tracking is not available right now.',
                style: TextStyle(fontSize: 15, color: AppColors.text1),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.fullscreen_exit),
                label: const Text('Exit Full Screen'),
              ),
            ],
          ),
        ),
      );
    }

    final incident = LatLng(report.currentLocation.latitude, report.currentLocation.longitude);

    return Dialog.fullscreen(
      child: ResponderTrackingMap(
        report: report,
        responder: LatLng(position.latitude, position.longitude),
        responderLabel: name.isEmpty ? 'Responder' : name,
        isFullScreen: true,
        initialCamera: initialCamera,
        title: name.isEmpty
            ? report.referenceNumber
            : '${report.referenceNumber}  •  $name',
        overlay: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: EtaCard(
            responder: position,
            incident: incident,
            isOnScene: report.status == ReportStatus.onScene,
          ),
        ),
        onToggleFullScreen: (_) => Navigator.of(context).pop(),
      ),
    );
  }
}

class _ResponderCard extends StatelessWidget {
  final ResponderModel? responder;

  /// Shown when the responder's profile document is missing, still loading
  /// or unreadable: the name stored on the report at dispatch time.
  final String fallbackName;

  const _ResponderCard({required this.responder, required this.fallbackName});

  @override
  Widget build(BuildContext context) {
    final r = responder;
    final name = r != null && r.fullName.trim().isNotEmpty
        ? r.fullName.trim()
        : fallbackName;

    final roleLine = [
      if (r != null) r.role.displayName,
      if (r != null && r.responderCode.isNotEmpty) r.responderCode,
    ].join('  •  ');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: AppColors.infoBg,
            child: Text(
              _initials(name),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.info,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Assigned responder' : name,
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text1,
                  ),
                ),
                if (roleLine.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      roleLine,
                      softWrap: true,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.text2,
                      ),
                    ),
                  ),
                if (r != null && r.contactNumber.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.phone_outlined,
                          size: 14,
                          color: AppColors.text2,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: SelectableText(
                            r.contactNumber,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.text1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (r != null && r.assignedAgencyName.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.business_outlined,
                          size: 14,
                          color: AppColors.text2,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            r.assignedAgencyName,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.text1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);

    if (parts.isEmpty) return '?';

    final first = parts.first[0];
    final last = parts.length > 1 ? parts.last[0] : '';

    return (first + last).toUpperCase();
  }
}

/// Icon + title (+ optional detail) in a soft box: the "nothing to show,
/// and here is why" state.
class _Notice extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? message;

  const _Notice({
    required this.icon,
    required this.color,
    required this.title,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  softWrap: true,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: color == AppColors.text2 ? AppColors.text1 : color,
                  ),
                ),
                if (message != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    message!,
                    softWrap: true,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.35,
                      color: AppColors.text2,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
