import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show CameraPosition;

import '/models/report_model.dart';
import '/viewmodels/report_pagination_viewmodel.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/map_widget.dart';

/// Opens the live incident map full screen, on top of the dashboard.
///
/// It shows the same incidents as the inline map (the tab's filtered
/// [activeReportsProvider], live) and shares its selection, so a pin selected
/// here is still selected when the dispatcher returns. [initialCamera] makes
/// the full-screen map open on the view the inline map was showing.
/// [onReportTap] opens the report dialog, which stacks on top of this one.
///
/// The "Exit Full Map" button on the map (or Esc) closes it and returns to
/// the Live Incidents tab layout.
Future<void> showFullMapDialog(
  BuildContext context, {
  CameraPosition? initialCamera,
  required void Function(ReportModel report) onReportTap,
}) {
  return showAppDialog<void>(
    context: context,
    useSafeArea: false,
    builder: (_) => _FullMapDialog(
      initialCamera: initialCamera,
      onReportTap: onReportTap,
    ),
  );
}

class _FullMapDialog extends ConsumerWidget {
  final CameraPosition? initialCamera;
  final void Function(ReportModel report) onReportTap;

  const _FullMapDialog({
    required this.initialCamera,
    required this.onReportTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(activeReportsProvider);

    return Dialog.fullscreen(
      child: MapWidget(
        reports: reports,
        trackResponders: true,
        showAllIncidentsButton: true,
        isFullScreen: true,
        initialCamera: initialCamera,
        // This dialog is itself the one open modal; the map only locks when
        // another dialog (a report) opens over it.
        modalBaseline: 1,
        onReportTap: onReportTap,
        onToggleFullScreen: (_) => Navigator.of(context).pop(),
      ),
    );
  }
}
