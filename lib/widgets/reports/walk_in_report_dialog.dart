import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/fire_type.dart';
import '/enum/police_concern_type.dart';
import '/enum/report_priority.dart';
import '/providers/admin/emergency_service_provider.dart'
    show locationPickerProvider;
import '/providers/auth_provider.dart';
import '/providers/station_location_provider.dart';
import '/providers/walk_in_report_provider.dart';
import '/state/admin/location_picker_state.dart';
import '/state/walk_in_report_state.dart';
import '/viewmodels/walk_in_report_viewmodel.dart';
import '/utils/admin/department_style.dart';
import '/utils/app_colors.dart';
import '/utils/report_priority_style.dart';
import '/utils/snackbar_helper.dart';
import '/utils/walk_in_report_helpers.dart';
import '/widgets/admin/location_picker_map.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/reports/report_detail_dialog.dart' show policeConcernTypeLabel;

/// Opens the "Log Walk-in Report" form.
Future<void> showLogWalkInReportDialog(BuildContext context, WidgetRef ref) {
  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const WalkInReportDialog(),
  );
}

/// Manual entry of a report from a person who came to the station instead of
/// using the app: who they are, what happened, where, and the fields that
/// belong to the dispatcher's department (Police: emergency or non-emergency;
/// Fire: the type of fire). The report is filed under the signed-in
/// dispatcher's own department and station (nothing to pick).
class WalkInReportDialog extends ConsumerStatefulWidget {
  const WalkInReportDialog({super.key});

  @override
  ConsumerState<WalkInReportDialog> createState() => _WalkInReportDialogState();
}

class _WalkInReportDialogState extends ConsumerState<WalkInReportDialog> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _contactController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _landmarkController = TextEditingController();

  // Set once the dispatcher presses Submit. From then on, missing items are
  // highlighted and listed next to the button.
  bool _attempted = false;

  @override
  void dispose() {
    _nameController.dispose();
    _contactController.dispose();
    _descriptionController.dispose();
    _landmarkController.dispose();
    super.dispose();
  }

  // ─── Actions ─────────────────────────────────────────────────────────────

  WalkInReportViewModel get _vm => ref.read(walkInReportProvider.notifier);

  /// Moves the pin to the dispatcher's own station (for something happening at
  /// or right outside the station). The picker flies the map there and looks
  /// up the address; the listener in [build] copies the point into the form.
  void _useStationLocation() {
    final ok = _vm.useStationLocation();

    if (!ok) {
      SnackbarHelper.showWarning(
        context,
        'Your station has no location on file yet.',
      );
      return;
    }

    final point = ref.read(walkInReportProvider).location;

    if (point == null) return;

    ref
        .read(locationPickerProvider.notifier)
        .setPointFromCoordinates(LatLng(point.latitude, point.longitude));
  }

  Future<void> _requestDiscard() async {
    if (ref.read(walkInReportProvider).isSubmitting) return;

    if (ref.read(walkInReportProvider).hasContent) {
      final discard = await showConfirmDialog(
        context,
        title: 'Throw away this report?',
        message: 'Everything you typed will be lost.',
        confirmLabel: 'Yes, Discard Report',
        cancelLabel: 'No, Keep Editing',
        tone: DialogTone.danger,
      );

      if (!discard || !mounted) return;
    }

    Navigator.of(context).pop();
  }

  Future<void> _onSubmitPressed() async {
    setState(() => _attempted = true);

    final formOk = _formKey.currentState?.validate() ?? false;

    if (!formOk || !ref.read(walkInReportProvider).isValid) return;

    final form = ref.read(walkInReportProvider);

    final confirmed = await showConfirmDialog(
      context,
      title: 'File this walk-in report?',
      message: _summary(form),
      confirmLabel: 'Yes, File Report',
      cancelLabel: 'No, Keep Editing',
    );

    if (!confirmed || !mounted) return;

    try {
      final result = await _vm.submit();

      if (!mounted) return;

      final alerted = result.alerted.isEmpty
          ? ''
          : ' Also alerting: ${result.alerted.map((s) => s.label).join(', ')}.';

      if (result.reachedQueue == false) {
        // Saved, but the station's response document did not appear in time.
        SnackbarHelper.showWarning(
          context,
          'Walk-in report ${result.referenceNumber} was saved, but it has not '
          'reached your station\'s queue yet. Check Live Incidents in a '
          'moment. If it is still missing, tell a Super Admin.',
        );
      } else {
        SnackbarHelper.showSuccess(
          context,
          'Walk-in report ${result.referenceNumber} was saved.$alerted',
        );
      }

      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;

      SnackbarHelper.showError(
        context,
        ref.read(walkInReportProvider).errorMessage ??
            'The report could not be created. Please try again.',
      );
    }
  }

  /// The facts that matter, so the dispatcher confirms what is about to be
  /// filed.
  String _summary(WalkInReportState s) {
    final who = s.reporterDeclined
        ? anonymousWalkInName
        : s.reporterName.trim();
    final kind = s.isPoliceNonEmergency
        ? 'Police, non-emergency (${policeConcernTypeLabel(s.policeConcern!)})'
        : s.isFire
            ? 'Fire (${s.fireType!.label})'
            : s.emergencyType.label;
    final alerted = s.isPoliceNonEmergency
        ? ''
        : [
            for (final service in walkInAlertOptions(s.emergencyType))
              if (s.alsoAlert.contains(service)) service.label,
          ].join(', ');

    return 'Type: $kind\n'
        'Priority: ${priorityLabel(s.priority)}\n'
        'Reporter: $who\n'
        '${alerted.isEmpty ? '' : 'Also alerting: $alerted\n'}'
        '\nIt goes to your station\'s queue right away.';
  }

  // ─── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(walkInReportProvider);
    final dispatcher = ref.watch(currentDispatcherProvider);
    final agency = dispatcher == null
        ? ''
        : (dispatcher.assignedAgencyName.isNotEmpty
            ? dispatcher.assignedAgencyName
            : dispatcher.assignedAgencyID);

    final busy = state.isSubmitting;
    final missing = _attempted ? state.missing : const <String>[];

    // The map is the only way to set the location: whenever the pin is
    // dropped, tapped, dragged or searched, the form follows.
    ref.listen<LocationPickerState>(locationPickerProvider, (prev, next) {
      final point = next.point;

      if (point == null || prev?.point == point) return;

      _vm.setCoordinates(
        point.latitude.toStringAsFixed(7),
        point.longitude.toStringAsFixed(7),
      );
    });

    return AppDialogShell(
      title: 'Log Walk-in Report',
      subtitle: 'Record a report from someone who came to the station.',
      referenceNumber: state.referenceNumber,
      icon: Icons.directions_walk_outlined,
      closeEnabled: !busy,
      onClose: _requestDiscard,
      actions: [
        DialogButton.quiet(
          label: 'Cancel and Discard',
          onPressed: busy ? null : _requestDiscard,
        ),
        DialogButton(
          label: 'Review and Submit',
          busyLabel: 'Submitting…',
          icon: Icons.fact_check_outlined,
          busy: busy,
          onPressed: _onSubmitPressed,
        ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: _attempted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DialogSections(
              children: [
                _reporterSection(state),
                _incidentSection(state, agency),
                _descriptionSection(state),
                if (!state.isPoliceNonEmergency) _alsoAlertSection(state),
                _locationSection(state),
              ],
            ),
            if (missing.isNotEmpty) ...[
              const SizedBox(height: 22),
              DialogCallout(
                tone: DialogTone.danger,
                title: 'Still needed before you can submit',
                message: missing.join(', '),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ─── Sections ────────────────────────────────────────────────────────────

  Widget _reporterSection(WalkInReportState state) {
    final declined = state.reporterDeclined;

    return DialogSection(
      icon: Icons.person_outline,
      title: 'Who Is Reporting?',
      description: 'The person at the counter. They have no account in the '
          'app, so the report is filed as a guest.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldHeader('Name'),
          TextFormField(
            controller: _nameController,
            enabled: !declined,
            textCapitalization: TextCapitalization.words,
            onChanged: _vm.setReporterName,
            decoration: _decoration(
              declined ? anonymousWalkInName : 'e.g. Juan Dela Cruz',
              disabled: declined,
            ),
            validator: (v) => declined ? null : walkInNameError(v ?? ''),
          ),
          const SizedBox(height: 4),
          CheckboxListTile(
            value: declined,
            onChanged: (v) => _vm.setReporterDeclined(v ?? false),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text(
              'Reporter declined to give details',
              style: TextStyle(fontSize: 13.5, color: AppColors.text1),
            ),
          ),
          const SizedBox(height: 6),
          _fieldHeader('Contact Number (Optional)'),
          TextFormField(
            controller: _contactController,
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]')),
            ],
            onChanged: _vm.setContactNumber,
            decoration: _decoration('e.g. +631234567890'),
            validator: (v) => walkInContactError(v ?? ''),
          ),
        ],
      ),
    );
  }

  Widget _incidentSection(WalkInReportState state, String agency) {
    final type = state.emergencyType;

    return DialogSection(
      icon: Icons.emergency_outlined,
      title: 'Type of Emergency',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Tooltip(
            message:
                'Reports are always filed under your own department and station.',
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                color: AppColors.dashBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Icon(type.icon, size: 18, color: type.color),
                  const SizedBox(width: 8),
                  Text(
                    type.label.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text1,
                    ),
                  ),
                  if (agency.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        agency,
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.text2,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  const Icon(Icons.lock_outline,
                      size: 16, color: AppColors.text3),
                ],
              ),
            ),
          ),
          if (state.isPolice) ..._policeFields(state),
          if (state.isFire) ..._fireFields(state),
        ],
      ),
    );
  }

  /// Police: is this an emergency, or a non-emergency (and which kind)?
  List<Widget> _policeFields(WalkInReportState state) {
    return [
      const SizedBox(height: 14),
      _fieldHeader('Is This an Emergency?'),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: false,
            icon: Icon(Icons.warning_amber_rounded, size: 16),
            label: Text('Emergency'),
          ),
          ButtonSegment(
            value: true,
            icon: Icon(Icons.event_note_outlined, size: 16),
            label: Text('Non-Emergency'),
          ),
        ],
        selected: {state.nonEmergency},
        onSelectionChanged: (s) => _vm.setNonEmergency(s.first),
      ),
      if (state.nonEmergency) ...[
        const SizedBox(height: 14),
        _fieldHeader('Type of Non-Emergency'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final concern in PoliceConcernTypeEnum.values)
              ChoiceChip(
                label: Text(policeConcernTypeLabel(concern)),
                selected: state.policeConcern == concern,
                onSelected: (picked) =>
                    _vm.setPoliceConcern(picked ? concern : null),
              ),
          ],
        ),
        if (_attempted && state.policeConcern == null)
          _chipError('Pick the type of non-emergency.'),
      ],
    ];
  }

  /// Fire: what kind of fire is it?
  List<Widget> _fireFields(WalkInReportState state) {
    return [
      const SizedBox(height: 14),
      _fieldHeader('Type of Fire'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final fire in FireTypeEnum.values)
            ChoiceChip(
              label: Text(fire.label),
              selected: state.fireType == fire,
              onSelected: (picked) => _vm.setFireType(picked ? fire : null),
            ),
        ],
      ),
      if (_attempted && state.fireType == null)
        _chipError('Pick the type of fire.'),
    ];
  }

  Widget _descriptionSection(WalkInReportState state) {
    return DialogSection(
      icon: Icons.notes_outlined,
      title: 'What Happened?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextFormField(
            controller: _descriptionController,
            minLines: 3,
            maxLines: 6,
            maxLength: 1000,
            textCapitalization: TextCapitalization.sentences,
            onChanged: _vm.setDescription,
            decoration: _decoration(
              'In the reporter\'s words: what, who is involved, any danger.',
            ),
            validator: (v) => walkInDescriptionError(v ?? ''),
          ),
          const SizedBox(height: 8),
          _fieldHeader('Priority'),
          SegmentedButton<ReportPriorityEnum>(
            showSelectedIcon: false,
            segments: [
              for (final p in ReportPriorityEnum.values)
                ButtonSegment(value: p, label: Text(priorityLabel(p))),
            ],
            selected: {state.priority},
            onSelectionChanged: (s) => _vm.setPriority(s.first),
          ),
          if (state.isPoliceNonEmergency)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Non-emergencies start at Low.',
                style: TextStyle(fontSize: 12, color: AppColors.text2),
              ),
            ),
        ],
      ),
    );
  }

  Widget _alsoAlertSection(WalkInReportState state) {
    return DialogSection(
      icon: Icons.add_alert_outlined,
      title: 'Also Alert (Optional)',
      description: 'Another service that should respond too. It is routed to '
          'that service\'s nearest station.',
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final service in walkInAlertOptions(state.emergencyType))
            FilterChip(
              avatar: Icon(service.icon, size: 16, color: service.color),
              label: Text(service.label),
              selected: state.alsoAlert.contains(service),
              onSelected: (_) => _vm.toggleAlso(service),
            ),
        ],
      ),
    );
  }

  Widget _locationSection(WalkInReportState state) {
    final picker = ref.watch(locationPickerProvider);
    final station = ref.watch(stationLocationProvider);

    // Opens on the dispatcher's own station when it is known (the camera only
    // moves there; no pin is dropped until the dispatcher chooses a spot).
    final center = station.isReady ? station.position : null;

    return DialogSection(
      icon: Icons.place_outlined,
      title: 'Where Did It Happen?',
      description: 'Search for the place, or click the map to drop a pin. '
          'Drag the pin to fine-tune it.',
      trailing: TextButton.icon(
        onPressed: _useStationLocation,
        icon: const Icon(Icons.home_work_outlined, size: 16),
        label: const Text('Use my station'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 380,
            child: LocationPickerMap(
              initialPoint: center,
              searchHint: 'Search a place or address',
            ),
          ),
          const SizedBox(height: 10),
          _pinReadout(state, picker),
          if (_attempted && state.location == null)
            _chipError('Drop a pin on the map to mark where it happened.'),
          const SizedBox(height: 14),
          _fieldHeader('Nearby Landmark (Optional)'),
          TextFormField(
            controller: _landmarkController,
            onChanged: _vm.setLandmark,
            decoration: _decoration('e.g. Beside the barangay hall'),
          ),
        ],
      ),
    );
  }

  /// What the pin currently points at, so the dispatcher can confirm it with
  /// the person at the counter.
  Widget _pinReadout(WalkInReportState state, LocationPickerState picker) {
    final point = state.location;
    final address = picker.address;

    final String text;

    if (point == null) {
      text = 'No pin yet.';
    } else {
      final coordinates =
          '${point.latitude.toStringAsFixed(6)}, ${point.longitude.toStringAsFixed(6)}';

      text = address == null || address.isEmpty
          ? coordinates
          : '$address\n$coordinates';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.location_on,
            size: 18,
            color: point == null ? AppColors.text3 : AppColors.brand,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: point == null ? AppColors.text3 : AppColors.text1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Pieces ──────────────────────────────────────────────────────────────

  Widget _fieldHeader(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.text1,
        ),
      ),
    );
  }

  Widget _chipError(String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11.5, color: AppColors.error),
      ),
    );
  }

  InputDecoration _decoration(String hint, {bool disabled = false}) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide(color: color, width: width),
        );

    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppColors.text3, fontSize: 14.5),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      filled: true,
      fillColor: disabled ? AppColors.dashBg : Colors.white,
      enabledBorder: border(AppColors.border),
      disabledBorder: border(AppColors.border),
      focusedBorder: border(AppColors.brand, 1.5),
      errorBorder: border(AppColors.error),
      focusedErrorBorder: border(AppColors.error, 1.5),
      errorStyle: const TextStyle(fontSize: 11.5),
    );
  }
}
