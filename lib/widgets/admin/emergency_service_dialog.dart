import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';
import '/models/admin/emergency_service_model.dart';
import '/providers/admin/emergency_service_provider.dart';
import '/state/admin/location_picker_state.dart';
import '/utils/app_colors.dart';
import '/utils/admin/department_style.dart';
import '/utils/coordinates.dart';
import '/utils/input_formatters.dart';
import '/utils/validators.dart';
import 'location_picker_map.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Create ([existing] == null) or edit a service. Resolves with the Station
/// ID (Firestore document ID) that was saved, or null if cancelled.
Future<String?> showEmergencyServiceDialog(
  BuildContext context, {
  EmergencyServiceModel? existing,
}) {
  return showAppDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EmergencyServiceDialog(existing: existing),
  );
}

class EmergencyServiceDialog extends ConsumerStatefulWidget {
  final EmergencyServiceModel? existing;

  const EmergencyServiceDialog({super.key, this.existing});

  @override
  ConsumerState<EmergencyServiceDialog> createState() =>
      _EmergencyServiceDialogState();
}

class _EmergencyServiceDialogState
    extends ConsumerState<EmergencyServiceDialog> {
  final _formKey = GlobalKey<FormState>();
  bool _submitAttempted = false;
  late final TextEditingController _stationId;
  late final TextEditingController _name;
  late final TextEditingController _contact;
  late final TextEditingController _address;
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  final _latFocus = FocusNode();
  final _lngFocus = FocusNode();

  // Typing "15.1450" then "120.5880" should move the map once, when the
  // admin pauses, not on every keystroke (each move costs a geocoder call).
  Timer? _typingPause;

  EmergencyType? _type;
  late bool _isActive;

  bool get _isEdit => widget.existing != null;

  static const _decimalKeyboard =
      TextInputType.numberWithOptions(decimal: true, signed: true);

  // Digits, one leading minus and dots only; the validators catch the rest.
  static final _decimalFormatters = <TextInputFormatter>[
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]')),
  ];

  @override
  void initState() {
    super.initState();

    final s = widget.existing;
    _stationId = TextEditingController(text: s?.id ?? '');
    _name = TextEditingController(text: s?.name ?? '');
    _contact = TextEditingController(text: s?.contactNumber ?? '');
    _address = TextEditingController(text: s?.address ?? '');
    _type = s?.type;
    _isActive = s?.isActive ?? true;

    final loc = s?.location;
    if (loc != null) _setCoordinateText(LatLng(loc.latitude, loc.longitude));

    // Leaving a coordinate field applies it straight away (no waiting for
    // the typing pause).
    _latFocus.addListener(_onCoordinateFocusChange);
    _lngFocus.addListener(_onCoordinateFocusChange);

    // Providers can't be changed while the widget tree is building.
    Future.microtask(() {
      ref.read(emergencyServiceProvider.notifier).clearError();
      if (loc != null) {
        ref
            .read(locationPickerProvider.notifier)
            .init(LatLng(loc.latitude, loc.longitude));
      }
    });
  }

  @override
  void dispose() {
    _typingPause?.cancel();
    _latFocus.dispose();
    _lngFocus.dispose();
    _stationId.dispose();
    _name.dispose();
    _contact.dispose();
    _address.dispose();
    _lat.dispose();
    _lng.dispose();
    super.dispose();
  }

  void _setCoordinateText(LatLng p) {
    _lat.text = p.latitude.toStringAsFixed(6);
    _lng.text = p.longitude.toStringAsFixed(6);
  }

  void _onCoordinateFocusChange() {
    if (!_latFocus.hasFocus && !_lngFocus.hasFocus) _applyTypedCoordinates();
  }

  void _onCoordinateTyped(String _) {
    _typingPause?.cancel();
    _typingPause = Timer(
      const Duration(milliseconds: 700),
      _applyTypedCoordinates,
    );
  }

  /// If both fields hold a valid coordinate, move the pin and the camera
  /// there; the picker then reverse-geocodes it into the Address field.
  /// Half-typed or out-of-range text is ignored (the field validators
  /// report it on save).
  void _applyTypedCoordinates() {
    _typingPause?.cancel();

    final point = parseLatLng(_lat.text, _lng.text);

    if (point == null) return;

    final current = ref.read(locationPickerProvider).point;

    if (current != null && sameSpot(current, point)) return;

    ref.read(locationPickerProvider.notifier).setPointFromCoordinates(point);
  }

  /// Turns on per-field error display on the first submit press, then runs
  /// the whole-form check. Nothing is validated while the user is typing.
  bool _submitValidates() {
    if (!_submitAttempted) setState(() => _submitAttempted = true);

    return _formKey.currentState?.validate() ?? false;
  }

  Future<void> _save() async {
    _typingPause?.cancel();

    // A second click before the button greys out must not save twice (a new
    // station would fail on the duplicate ID, an edit would write twice).
    if (ref.read(emergencyServiceProvider).isSaving) return;

    if (!_submitValidates()) return;

    // The fields are the source of truth: the validators above guarantee
    // they hold a valid point, even if the typing pause has not fired yet.
    final point = parseLatLng(_lat.text, _lng.text)!;

    final service = EmergencyServiceModel(
      // Station IDs are upper-case by convention (ACPO-04).
      id: _isEdit
          ? widget.existing!.id
          : _stationId.text.trim().toUpperCase(),
      name: Validators.clean(_name.text),
      type: _type!,
      address: Validators.clean(_address.text),
      contactNumber: PhoneNumber.normalize(_contact.text)!,
      isActive: _isActive,
      location: GeoPoint(point.latitude, point.longitude),
    );

    final id = await ref
        .read(emergencyServiceProvider.notifier)
        .save(service, isNew: !_isEdit);

    if (!mounted || id == null) return;

    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final saving = ref.watch(emergencyServiceProvider).isSaving;
    final error = ref.watch(emergencyServiceProvider).errorMessage;

    // Search result picked / map tapped / marker dragged: auto-fill the form
    // fields. Skipped when the fields already show this spot, so what the
    // admin typed ("15.1450") is not rewritten as "15.145000" under their
    // cursor.
    ref.listen<LocationPickerState>(locationPickerProvider, (prev, next) {
      if (prev?.point != next.point && next.point != null) {
        final typed = parseLatLng(_lat.text, _lng.text);

        if (typed == null || !sameSpot(typed, next.point!)) {
          _setCoordinateText(next.point!);
        }
      }

      if (prev?.addressVersion != next.addressVersion &&
          next.address != null) {
        _address.text = next.address!;
      }
    });

    // The form and map need a fixed height of their own; the form scrolls
    // inside it. Shrinks on short screens.
    final bodyHeight =
        (MediaQuery.sizeOf(context).height * 0.9 - 220).clamp(360.0, 600.0);

    return AppDialogShell(
      title: _isEdit
          ? 'Edit Station ${widget.existing!.id}'
          : 'Add Emergency Service Station',
      subtitle: 'Search for the station, click the map, drag the pin, or type '
          'the coordinates. The pin, coordinates and address update '
          'together.',
      icon: Icons.local_hospital_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.extraWide,
      scrollBody: false,
      closeEnabled: !saving,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: saving ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: _isEdit ? 'Save Changes' : 'Add This Station',
          busyLabel: 'Saving…',
          busy: saving,
          onPressed: _save,
        ),
      ],
      child: SizedBox(
        height: bodyHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 380, child: _buildForm(saving, error)),
            const SizedBox(width: 24),
            Expanded(
              child: LocationPickerMap(
                initialPoint: widget.existing?.location == null
                    ? null
                    : LatLng(
                        widget.existing!.location!.latitude,
                        widget.existing!.location!.longitude,
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForm(bool saving, String? error) {
    return SingleChildScrollView(
      child: Form(
        key: _formKey,
        // Errors stay hidden until the first press of the submit button;
        // after that, each field re-checks as it is edited.
        autovalidateMode: _submitAttempted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (error != null) ...[
              DialogCallout(
                tone: DialogTone.danger,
                title: 'The station could not be saved',
                message: error,
              ),
              const SizedBox(height: 14),
            ],
            // The Firestore document ID. Free text so each agency can keep
            // its own scheme (ACPO-04, BFP-01, ACDRRMO-02...). Fixed once
            // created: dispatcher accounts point at it.
            TextFormField(
              controller: _stationId,
              enabled: !saving && !_isEdit,
              inputFormatters: AppInputFormatters.stationId(),
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Station ID',
                hintText: 'e.g. ACPO-04, BFP-01, ACDRRMO-02',
                border: const OutlineInputBorder(),
                helperText: _isEdit
                    ? 'This cannot be changed after the station is created'
                    : 'Capital letters, a hyphen, then 2-3 digits. It cannot '
                        'be changed later.',
              ),
              validator: _isEdit
                  ? null
                  : (v) => Validators.stationId(
                        v,
                        taken: (ref.read(emergencyServicesProvider).value ??
                                const <EmergencyServiceModel>[])
                            .map((s) => s.id),
                      ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _name,
              enabled: !saving,
              textCapitalization: TextCapitalization.words,
              inputFormatters: AppInputFormatters.singleLine(),
              decoration: const InputDecoration(
                labelText: 'Station Name',
                border: OutlineInputBorder(),
              ),
              validator: Validators.stationName,
            ),
            const SizedBox(height: 14),
            // Type is fixed after creation.
            DropdownButtonFormField<EmergencyType>(
              initialValue: _type,
              decoration: InputDecoration(
                labelText: 'Type of Service',
                border: const OutlineInputBorder(),
                helperText: _isEdit ? 'This cannot be changed after the station is created' : null,
              ),
              items: [
                for (final t in EmergencyType.values)
                  DropdownMenuItem(
                    value: t,
                    child: Row(
                      children: [
                        Icon(t.icon, size: 18, color: t.color),
                        const SizedBox(width: 8),
                        Text(t.label),
                      ],
                    ),
                  ),
              ],
              onChanged: (saving || _isEdit) ? null : (v) => setState(() => _type = v),
              validator: (v) => v == null ? 'Please choose a type of service' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _contact,
              enabled: !saving,
              keyboardType: TextInputType.phone,
              inputFormatters: AppInputFormatters.phone(),
              decoration: const InputDecoration(
                labelText: 'Contact Number',
                hintText: '09XXXXXXXXX, 0455551234 or 911',
                helperText: 'A mobile number, a landline with its area code, '
                    'or a hotline.',
                border: OutlineInputBorder(),
              ),
              validator: Validators.stationPhone,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _address,
              enabled: !saving,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Address',
                border: OutlineInputBorder(),
                helperText: 'Filled in from the pin. You can edit it if needed.',
              ),
              inputFormatters: [LengthLimitingTextInputFormatter(250)],
              validator: Validators.address,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _lat,
                    focusNode: _latFocus,
                    enabled: !saving,
                    keyboardType: _decimalKeyboard,
                    inputFormatters: _decimalFormatters,
                    onChanged: _onCoordinateTyped,
                    onFieldSubmitted: (_) => _applyTypedCoordinates(),
                    decoration: const InputDecoration(
                      labelText: 'Latitude',
                      hintText: '15.1450',
                      border: OutlineInputBorder(),
                    ),
                    validator: Validators.latitude,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _lng,
                    focusNode: _lngFocus,
                    enabled: !saving,
                    keyboardType: _decimalKeyboard,
                    inputFormatters: _decimalFormatters,
                    onChanged: _onCoordinateTyped,
                    onFieldSubmitted: (_) => _applyTypedCoordinates(),
                    decoration: const InputDecoration(
                      labelText: 'Longitude',
                      hintText: '120.5880',
                      border: OutlineInputBorder(),
                    ),
                    validator: Validators.longitude,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Station Is Active', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Stations that are not active cannot be chosen for new reports.'),
              value: _isActive,
              onChanged: saving ? null : (v) => setState(() => _isActive = v),
            ),
          ],
        ),
      ),
    );
  }
}