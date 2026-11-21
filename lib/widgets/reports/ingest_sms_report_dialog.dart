import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '/enum/emergency_type.dart';
import '/enum/verification_status.dart';
import '/models/report_model.dart';
import '/models/reporter_match.dart';
import '/providers/admin/emergency_service_provider.dart'
    show locationPickerProvider;
import '/providers/auth_provider.dart';
import '/providers/ingest_sms_report_provider.dart';
import '/providers/station_location_provider.dart';
import '/state/admin/location_picker_state.dart';
import '/state/ingest_sms_report_state.dart';
import '/utils/admin/department_style.dart';
import '/utils/angeles_city_bounds.dart';
import '/utils/app_colors.dart';
import '/services/clock/app_clock.dart';
import '/utils/coordinate_input.dart';
import '/utils/relative_time.dart';
import '/utils/reporter_search.dart' show reporterQueryTokens;
import '/utils/report_priority_style.dart';
import '/utils/sms_report_helpers.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/admin/location_picker_map.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Opens the "Log SMS Report" form. If a draft was minimized, it opens with
/// everything the dispatcher had already entered.
Future<void> showLogSmsReportDialog(BuildContext context, WidgetRef ref) {
  ref.read(ingestSmsReportProvider.notifier).resume();

  return showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const IngestSmsReportDialog(),
  );
}

/// Manual entry of a report that arrived by SMS: who reported it, the
/// pre-call guidance answers, a landmark and the pin. The report is filed
/// under the signed-in dispatcher's own department and agency (nothing to
/// pick). "Minimize" parks the form in a dock; "Cancel" / the X discard it.
class IngestSmsReportDialog extends ConsumerStatefulWidget {
  const IngestSmsReportDialog({super.key});

  @override
  ConsumerState<IngestSmsReportDialog> createState() =>
      _IngestSmsReportDialogState();
}

class _IngestSmsReportDialogState extends ConsumerState<IngestSmsReportDialog> {
  final _formKey = GlobalKey<FormState>();
  final _contactFocus = FocusNode();

  late final TextEditingController _reporterController;
  late final TextEditingController _contactController;
  late final TextEditingController _landmarkController;
  late final TextEditingController _reportedAtController;
  late final TextEditingController _accuracyController;
  late final TextEditingController _suspectController;

  Timer? _lookupDebounce;

  // Set once the dispatcher presses Submit. From then on, missing items are
  // highlighted and listed next to the button.
  bool _attempted = false;

  @override
  void initState() {
    super.initState();

    // Start from the saved draft: empty for a new report, filled when the
    // dispatcher resumes a minimized one.
    final draft = ref.read(ingestSmsReportProvider);

    _reporterController = TextEditingController(text: draft.reporterQuery);
    _contactController = TextEditingController(text: draft.contactNumber);
    _landmarkController = TextEditingController(text: draft.landmark);
    _reportedAtController = TextEditingController(text: draft.reportedAtText);
    _accuracyController = TextEditingController(text: draft.accuracyText);
    _suspectController = TextEditingController(text: draft.suspectDescription);

    // Look the number up when the field loses focus as well as on a typing
    // pause, so tabbing onward never leaves it unchecked.
    _contactFocus.addListener(() {
      if (!_contactFocus.hasFocus && mounted) {
        _lookupDebounce?.cancel();
        ref
            .read(ingestSmsReportProvider.notifier)
            .lookupContact(_contactController.text);
      }
    });

    // Resuming a draft that already has a pin: put the map's pin back on it
    // (the picker keeps nothing while the form is minimized). The listener in
    // [build] copies the point into the form again, unchanged.
    final saved = draft.location;

    if (saved != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;

        ref
            .read(locationPickerProvider.notifier)
            .setPointFromCoordinates(LatLng(saved.latitude, saved.longitude));
      });
    }

    // Resuming a draft: make sure the number has been checked.
    if (draft.contactNumber.trim().isNotEmpty && !draft.reporterPicked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref
              .read(ingestSmsReportProvider.notifier)
              .lookupContact(_contactController.text);
        }
      });
    }
  }

  @override
  void dispose() {
    _lookupDebounce?.cancel();
    _reporterController.dispose();
    _contactController.dispose();
    _landmarkController.dispose();
    _reportedAtController.dispose();
    _accuracyController.dispose();
    _suspectController.dispose();
    _contactFocus.dispose();
    super.dispose();
  }

  // ─── Actions ─────────────────────────────────────────────────────────────

  void _onContactChanged(String value) {
    final vm = ref.read(ingestSmsReportProvider.notifier);

    vm.setContactNumber(value);

    _lookupDebounce?.cancel();
    _lookupDebounce = Timer(const Duration(milliseconds: 600), () {
      if (mounted) vm.lookupContact(_contactController.text);
    });
  }

  void _clearReporter() {
    _reporterController.clear();
    ref.read(ingestSmsReportProvider.notifier).clearReporter();
  }

  /// Park the form in the dock. Nothing is lost; "Resume" brings it back.
  void _minimize() {
    ref.read(ingestSmsReportProvider.notifier).minimize();
    Navigator.of(context).pop();
  }

  /// Cancel / X: discard the draft (after a check when something is typed).
  Future<void> _requestDiscard() async {
    final vm = ref.read(ingestSmsReportProvider.notifier);

    if (ref.read(ingestSmsReportProvider).isSubmitting) return;

    if (ref.read(ingestSmsReportProvider).hasContent) {
      final discard = await showConfirmDialog(
        context,
        title: 'Throw away this report?',
        message: 'Everything you typed will be lost. If you want to finish '
            'it later, press "Minimize" instead.',
        confirmLabel: 'Yes, Discard Report',
        cancelLabel: 'No, Keep Editing',
        tone: DialogTone.danger,
      );

      if (!discard || !mounted) return;
    }

    vm.discard();
    Navigator.of(context).pop();
  }

  Future<void> _onSubmitPressed(String agency) async {
    // The button is disabled for an unverified reporter; this is the backstop.
    if (ref.read(ingestSmsReportProvider).isReporterRestricted) return;

    setState(() => _attempted = true);

    final formOk = _formKey.currentState?.validate() ?? false;

    // The pin has no text box to validate: it is checked here, and the
    // "Drop a pin" note shows because _attempted is set.
    if (!formOk ||
        !ref.read(ingestSmsReportProvider).allQuestionsAnswered ||
        ref.read(ingestSmsReportProvider).location == null) {
      return;
    }

    // Settle the reporter first (a lookup may still be running), so the
    // summary shows who the report will really be filed under.
    await ref
        .read(ingestSmsReportProvider.notifier)
        .lookupContact(_contactController.text);

    if (!mounted) return;

    // The lookup above may just have linked an unverified account: the
    // banner and the locked form then show, and nothing is confirmed.
    if (ref.read(ingestSmsReportProvider).isReporterRestricted) return;

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => _ConfirmDialog(
        state: ref.read(ingestSmsReportProvider),
        agency: agency,
      ),
    );

    if (confirmed != true || !mounted) return;

    // Same reporter, same kind of emergency, close by, recently, and the
    // earlier report is still open: ask whether this is the same incident
    // rather than guessing. Nothing has been filed yet, so closing the
    // question with the X simply leaves the form as it is.
    final existing =
        ref.read(ingestSmsReportProvider.notifier).findDuplicate();
    String? sameIncidentAs;
    var confirmedNewIncident = false;

    if (existing != null) {
      final same = await showAppDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => _SameIncidentDialog(existing: existing),
      );

      if (same == null || !mounted) return;

      sameIncidentAs = same ? existing.reportID : null;
      confirmedNewIncident = !same;
    }

    // Read before submitting: a successful submit resets the draft.
    final draft = ref.read(ingestSmsReportProvider);
    final alerted = deriveSmsRouting(
      draft.emergencyType,
      [for (final g in draft.guidance) g.answer],
    ).secondaryServices;

    try {
      final reference = await ref
          .read(ingestSmsReportProvider.notifier)
          .submit(
            sameIncidentAs: sameIncidentAs,
            confirmedNewIncident: confirmedNewIncident,
          );

      if (!mounted) return;

      // The messenger lives above the Navigator, so the snackbar survives the
      // pop below.
      SnackbarHelper.showSuccess(
        context,
        sameIncidentAs != null
            // Folded into the earlier report by the server: it shows up there
            // as a follow-up, not as a row of its own.
            ? 'SMS report $reference was added to '
                '${existing!.referenceNumber} as a follow-up.'
            : alerted.isEmpty
                ? 'SMS report $reference was saved.'
                : 'SMS report $reference was saved. Also alerting: '
                    '${alerted.map((s) => s.label).join(', ')}.',
      );
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;

      SnackbarHelper.showError(
        context,
        ref.read(ingestSmsReportProvider).errorMessage ??
            'The report could not be created. Please try again.',
      );
    }
  }

  /// What still blocks "Submit Report" (used for the footer summary).
  List<String> _missing(IngestSmsReportState state) {
    final missing = <String>[];

    if (state.contactNumber.replaceAll(RegExp(r'\D'), '').length < 7) {
      missing.add('the contact number');
    }

    if (state.location == null) missing.add('a pin on the map');

    final unanswered = state.guidance.where((g) => g.answer == null).length;

    if (unanswered > 0) {
      missing.add(
        '$unanswered safety question${unanswered == 1 ? '' : 's'} to answer',
      );
    }

    return missing;
  }

  // ─── Build ───────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ingestSmsReportProvider);
    final dispatcher = ref.watch(currentDispatcherProvider);
    final agency = dispatcher == null
        ? ''
        : (dispatcher.assignedAgencyName.isNotEmpty
            ? dispatcher.assignedAgencyName
            : dispatcher.assignedAgencyID);

    // The ViewModel fills these (picking a suggestion, or a contact lookup
    // that finds the account): keep the text boxes in step.
    ref.listen<String>(
      ingestSmsReportProvider.select((s) => s.reporterQuery),
      (_, next) {
        if (_reporterController.text != next) _reporterController.text = next;
      },
    );
    ref.listen<String>(
      ingestSmsReportProvider.select((s) => s.contactNumber),
      (_, next) {
        if (_contactController.text != next) _contactController.text = next;
      },
    );

    // The map is the only way to set the location: whenever the pin is
    // dropped, tapped, dragged, searched or typed in, the form follows.
    ref.listen<LocationPickerState>(locationPickerProvider, (prev, next) {
      final point = next.point;

      if (point == null || prev?.point == point) return;

      ref.read(ingestSmsReportProvider.notifier).setCoordinates(
            point.latitude.toStringAsFixed(7),
            point.longitude.toStringAsFixed(7),
          );
    });

    final busy = state.isSubmitting;
    final locked = state.isReporterRestricted;
    final missing = _attempted ? _missing(state) : const <String>[];

    return AppDialogShell(
      title: 'Log SMS Report',
      subtitle: 'Record an emergency that was reported by text message.',
      referenceNumber: state.referenceNumber,
      icon: Icons.sms_outlined,
      closeEnabled: !busy,
      // The X throws the draft away (after asking), like Cancel.
      onClose: _requestDiscard,
      // Pinned above the scrolling body, so it is always in view.
      banner: locked ? _unverifiedBanner(state) : null,
      actions: [
        Tooltip(
          message: 'Hide this form and keep what you have typed. Bring it '
              'back from the box at the bottom right.',
          child: DialogButton.secondary(
            label: 'Minimize (Finish Later)',
            icon: Icons.remove,
            onPressed: busy ? null : _minimize,
          ),
        ),
        DialogButton.quiet(
          label: 'Cancel and Discard',
          onPressed: busy ? null : _requestDiscard,
        ),
        Tooltip(
          message: locked ? unverifiedReporterWarning : '',
          child: DialogButton(
            label: 'Review and Submit',
            busyLabel: 'Submitting…',
            icon: Icons.fact_check_outlined,
            busy: busy,
            // null = disabled and greyed while the reporter is unverified.
            onPressed: locked ? null : () => _onSubmitPressed(agency),
          ),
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
                _lockable(locked, _incidentSection(state, agency)),
                _lockable(locked, _guidanceSection(state)),
                _lockable(locked, _locationSection(state)),
                _lockable(locked, _smsDetailsSection(locked)),
                _lockable(locked, _landmarkSection(locked)),
                // Police reports only: who the reporter says did it.
                if (state.emergencyType == EmergencyType.police)
                  _lockable(locked, _suspectSection(locked)),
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

  // ─── Unverified reporter lockdown ────────────────────────────────────────

  /// Greys out and blocks everything inside [child] while [locked]: no
  /// clicks, no keyboard focus. Always wraps (only the values change), so the
  /// fields underneath keep their state when the lock comes and goes, and
  /// whatever was typed is still there once an account is verified or the
  /// reporter is changed.
  Widget _lockable(bool locked, Widget child) {
    return IgnorePointer(
      ignoring: locked,
      child: ExcludeFocus(
        excluding: locked,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: locked ? 0.45 : 1,
          child: child,
        ),
      ),
    );
  }

  Widget _unverifiedBanner(IngestSmsReportState state) {
    final rejected = state.matchedReporter?.verificationStatus ==
        VerificationStatusEnum.rejected;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        kDialogPadding,
        12,
        kDialogPadding,
        12,
      ),
      child: DialogCallout(
        tone: DialogTone.danger,
        icon: Icons.gpp_maybe_outlined,
        title: rejected
            ? 'Unverified reporter · verification rejected'
            : 'Unverified reporter · verification pending',
        message: '$unverifiedReporterWarning\n\n'
            'Clear the reporter above to choose a different account.',
      ),
    );
  }

  // ─── Sections ────────────────────────────────────────────────────────────

  Widget _reporterSection(IngestSmsReportState state) {
    final vm = ref.read(ingestSmsReportProvider.notifier);
    final query = state.reporterQuery.trim();

    final showNoMatch = !state.reporterPicked &&
        !state.isSearching &&
        state.searchedQuery == query &&
        state.suggestions.isEmpty &&
        query.length >= 2;

    return DialogSection(
      icon: Icons.person_search_outlined,
      title: 'Who Reported It',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _fieldHeader('Search by reporter name'),
          TextFormField(
            controller: _reporterController,
            autofocus: state.reporterQuery.isEmpty,
            onChanged: vm.setReporterQuery,
            // Enter picks the top suggestion, same as clicking it.
            onFieldSubmitted: (_) => vm.selectFirstSuggestion(),
            decoration: _decoration(
              'Type the reporter\'s name',
            ).copyWith(
              prefixIcon: const Icon(Icons.search, size: 18),
              suffixIcon: state.isSearching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : (state.reporterQuery.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear the reporter',
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: _clearReporter,
                        )),
            ),
          ),
          if (state.suggestions.isNotEmpty && !state.reporterPicked)
            _suggestionList(state.suggestions, query),
          if (showNoMatch)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: _StatusLine(
                icon: Icon(Icons.person_off_outlined,
                    size: 16, color: AppColors.text2),
                text: 'No matching account was found. Enter the contact number below '
                    'to file this as a guest report.',
                color: AppColors.text2,
              ),
            ),
          if (state.searchError != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: _StatusLine(
                icon: const Icon(Icons.error_outline,
                    size: 16, color: AppColors.error),
                text: state.searchError!,
                color: AppColors.error,
              ),
            ),
          const SizedBox(height: 12),
          _contactField(state.isReporterRestricted),
          const SizedBox(height: 8),
          _reporterStatus(state),
        ],
      ),
    );
  }

  /// [name] split into plain and bold parts, bolding the start of each name
  /// word that a typed word matched (case-insensitive), so a partial match
  /// shows why this account was suggested.
  List<InlineSpan> _highlightName(String name, String query) {
    final lower = name.toLowerCase();
    final bold = List<bool>.filled(name.length, false);

    for (final token in reporterQueryTokens(query.toLowerCase())) {
      var from = 0;

      while (true) {
        final at = lower.indexOf(token, from);

        if (at < 0) break;

        final startsWord = at == 0 || RegExp(r'\s').hasMatch(lower[at - 1]);

        if (startsWord) {
          for (var i = at; i < at + token.length; i++) {
            bold[i] = true;
          }
        }

        from = at + 1;
      }
    }

    const boldStyle = TextStyle(
      fontWeight: FontWeight.w700,
      color: AppColors.text1,
    );

    final spans = <InlineSpan>[];
    var runStart = 0;

    for (var i = 1; i <= name.length; i++) {
      if (i == name.length || bold[i] != bold[runStart]) {
        spans.add(TextSpan(
          text: name.substring(runStart, i),
          style: bold[runStart] ? boldStyle : null,
        ));
        runStart = i;
      }
    }

    return spans;
  }

  Widget _suggestionList(List<ReporterMatch> suggestions, String query) {
    final vm = ref.read(ingestSmsReportProvider.notifier);

    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxHeight: 240),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: suggestions.length,
        separatorBuilder: (_, __) =>
            const Divider(height: 1, color: AppColors.border),
        itemBuilder: (context, i) {
          final s = suggestions[i];

          return ListTile(
            dense: true,
            leading: const Icon(Icons.person_outline, size: 20),
            title: Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 14, color: AppColors.text1),
                children: s.fullName.isEmpty
                    ? const [TextSpan(text: '(no name)')]
                    : _highlightName(s.fullName, query),
              ),
            ),
            subtitle: Text.rich(
              TextSpan(
                style:
                    const TextStyle(fontSize: 12.5, color: AppColors.text2),
                children: [
                  // The contact number is shown only to tell apart people who
                  // share a name; it is not searched.
                  if (s.contactNumber.isNotEmpty)
                    TextSpan(text: s.contactNumber),
                  if (!s.isVerified)
                    TextSpan(
                      text: s.contactNumber.isEmpty
                          ? 'UNVERIFIED'
                          : '  •  UNVERIFIED',
                    ),
                ],
              ),
              softWrap: true,
            ),
            onTap: () => vm.selectReporter(s),
          );
        },
      ),
    );
  }

  Widget _contactField(bool locked) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldHeader('Contact Number'),
        TextFormField(
          controller: _contactController,
          focusNode: _contactFocus,
          enabled: !locked,
          keyboardType: TextInputType.phone,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]')),
          ],
          onChanged: _onContactChanged,
          onFieldSubmitted: (v) =>
              ref.read(ingestSmsReportProvider.notifier).lookupContact(v),
          decoration: _decoration('e.g. +631234567890', locked: locked),
          validator: (v) =>
              (v == null || v.replaceAll(RegExp(r'\D'), '').length < 7)
                  ? 'Please enter the reporter\'s contact number'
                  : null,
        ),
      ],
    );
  }

  Widget _incidentSection(IngestSmsReportState state, String agency) {
    final type = state.emergencyType;

    return DialogSection(
      icon: Icons.emergency_outlined,
      title: 'Type of Emergency',
      child: Tooltip(
        message: 'Reports are always filed under your own department and station.',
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
              const Icon(Icons.lock_outline, size: 16, color: AppColors.text3),
            ],
          ),
        ),
      ),
    );
  }

  Widget _guidanceSection(IngestSmsReportState state) {
    final vm = ref.read(ingestSmsReportProvider.notifier);
    final answered = state.guidance.where((g) => g.answer != null).length;
    final total = state.guidance.length;
    final done = answered == total;

    return DialogSection(
      icon: Icons.fact_check_outlined,
      title: 'Safety Questions',
      description: 'Answer each question with Yes or No. The answers decide '
          'how urgent the report is and which other services are alerted.',
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: (done ? AppColors.success : AppColors.text3)
              .withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          '$answered of $total answered',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: done ? const Color(0xFF15803D) : AppColors.text2,
          ),
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < state.guidance.length; i++)
            _questionRow(
              question: state.guidance[i].question,
              answer: state.guidance[i].answer,
              highlight: _attempted && state.guidance[i].answer == null,
              onChanged: (v) => vm.setAnswer(i, v),
              enabled: !state.isReporterRestricted,
              isLast: i == state.guidance.length - 1,
            ),
        ],
      ),
    );
  }

  Widget _landmarkSection(bool locked) {
    final vm = ref.read(ingestSmsReportProvider.notifier);

    return DialogSection(
      icon: Icons.flag_outlined,
      title: 'Nearby Landmark (Optional)',
      child: TextFormField(
        controller: _landmarkController,
        enabled: !locked,
        onChanged: vm.setLandmark,
        decoration: _decoration('e.g. Beside the barangay hall', locked: locked),
      ),
    );
  }

  /// The "Date:" and "Accuracy:" lines of the SMS. Both optional: the date
  /// is when the reporter's phone wrote the message (the report itself is
  /// still stamped with the time it was logged), the accuracy is how close
  /// the phone's GPS says the pin is, in metres.
  Widget _smsDetailsSection(bool locked) {
    final vm = ref.read(ingestSmsReportProvider.notifier);

    return DialogSection(
      icon: Icons.schedule_outlined,
      title: 'SMS Details (Optional)',
      description: 'Copy the Date and Accuracy lines from the text message. '
          'The accuracy shows as a circle around the pin on the map.',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _fieldHeader('Date and Time Sent'),
                TextFormField(
                  controller: _reportedAtController,
                  enabled: !locked,
                  keyboardType: TextInputType.datetime,
                  onChanged: vm.setReportedAtText,
                  decoration: _decoration('2026-11-19 14:05', locked: locked)
                      .copyWith(
                    suffixIcon: IconButton(
                      tooltip: 'Pick date and time',
                      icon: const Icon(Icons.edit_calendar_outlined, size: 20),
                      onPressed: locked ? null : _pickReportedAt,
                    ),
                  ),
                  validator: (v) => smsDateTimeError(v ?? ''),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _fieldHeader('Location Accuracy (m)'),
                TextFormField(
                  controller: _accuracyController,
                  enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,±\s mM]')),
                  ],
                  onChanged: vm.setAccuracyText,
                  decoration: _decoration('±12 m', locked: locked),
                  validator: (v) => accuracyError(v ?? ''),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Date picker, then time picker, writing the same `yyyy-MM-dd HH:mm` text
  /// the SMS carries.
  Future<void> _pickReportedAt() async {
    final now = AppClock.now();
    final current = parseSmsDateTime(_reportedAtController.text) ?? now;

    final date = await showDatePicker(
      context: context,
      initialDate: current.isAfter(now) ? now : current,
      firstDate: DateTime(now.year - 1),
      lastDate: now,
    );

    if (date == null || !mounted) return;

    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(current),
    );

    if (time == null || !mounted) return;

    final text = formatSmsDateTime(
      DateTime(date.year, date.month, date.day, time.hour, time.minute),
    );

    _reportedAtController.text = text;
    ref.read(ingestSmsReportProvider.notifier).setReportedAtText(text);
  }

  /// Optional, police reports only.
  Widget _suspectSection(bool locked) {
    final vm = ref.read(ingestSmsReportProvider.notifier);

    return DialogSection(
      icon: Icons.person_search_outlined,
      title: 'Suspect (Optional)',
      description: 'What the reporter said about the suspect: appearance, '
          'name, clothing, vehicle, which way they went.',
      child: TextFormField(
        controller: _suspectController,
        enabled: !locked,
        minLines: 2,
        maxLines: 4,
        maxLength: 500,
        onChanged: vm.setSuspectDescription,
        decoration: _decoration(
          'e.g. Male, black jacket, red motorcycle, headed north',
          locked: locked,
        ),
      ),
    );
  }

  Widget _locationSection(IngestSmsReportState state) {
    final picker = ref.watch(locationPickerProvider);
    final station = ref.watch(stationLocationProvider);

    // Opens on the pin of a resumed draft, otherwise on the dispatcher's own
    // station when it is known (the camera only moves there; no pin is
    // dropped until the dispatcher chooses a spot).
    final saved = state.location;
    final start = saved != null
        ? LatLng(saved.latitude, saved.longitude)
        : (station.isReady ? station.position : null);

    return DialogSection(
      icon: Icons.place_outlined,
      title: 'Where Did It Happen?',
      description: 'Search for the place, or click the map to drop a pin. '
          'Drag the pin to fine-tune it. The map covers Angeles City only.',
      trailing: TextButton.icon(
        onPressed: _enterCoordinates,
        icon: const Icon(Icons.pin_drop_outlined, size: 16),
        label: const Text('Enter coordinates'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 380,
            child: LocationPickerMap(
              initialPoint: start,
              searchHint: 'Search a place or address',
              restrictToAngelesCity: true,
              // The SMS "Accuracy:" line, drawn as a circle around the pin.
              accuracyMeters: state.accuracyMeters,
            ),
          ),
          const SizedBox(height: 10),
          _pinReadout(state, picker),
          if (_attempted && state.location == null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: _StatusLine(
                icon: Icon(Icons.error_outline,
                    size: 16, color: AppColors.error),
                text: 'Drop a pin on the map to mark where it happened.',
                color: AppColors.error,
              ),
            ),
        ],
      ),
    );
  }

  /// What the pin currently points at: the address (when the lookup found
  /// one) and the exact coordinates, selectable so they can be copied.
  Widget _pinReadout(IngestSmsReportState state, LocationPickerState picker) {
    final point = state.location;
    final address = picker.isLookingUpAddress ? null : picker.address;

    final String text;

    if (point == null) {
      text = 'No pin yet.';
    } else {
      final coordinates = '${point.latitude.toStringAsFixed(6)}, '
          '${point.longitude.toStringAsFixed(6)}';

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
            child: SelectableText(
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

  /// For a point that arrives as numbers (the SMS text carries them): opens a
  /// small box to paste or adjust "latitude, longitude". A valid point inside
  /// Angeles City moves the pin and the camera; the listener in [build] then
  /// copies it into the form.
  Future<void> _enterCoordinates() async {
    final current = ref.read(ingestSmsReportProvider).location;

    final point = await showAppDialog<LatLng>(
      context: context,
      builder: (_) => _CoordinateEntryDialog(
        initial: current == null
            ? null
            : LatLng(current.latitude, current.longitude),
      ),
    );

    if (point == null || !mounted) return;

    ref.read(locationPickerProvider.notifier).setPointFromCoordinates(point);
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

  Widget _reporterStatus(IngestSmsReportState state) {
    if (state.isLookingUp) {
      return const _StatusLine(
        icon: SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        text: 'Looking up the account…',
        color: AppColors.text2,
      );
    }

    final match = state.matchedReporter;

    if (match != null && !match.isVerified) {
      return _StatusLine(
        icon: const Icon(Icons.warning_amber_rounded,
            size: 16, color: AppColors.error),
        text: '${match.displayLabel} is linked, but the account is '
            'unverified.',
        color: AppColors.error,
      );
    }

    if (match != null) {
      return _StatusLine(
        icon: const Icon(Icons.check_circle, size: 16, color: AppColors.success),
        text:
            'Linked to ${match.fullName.isEmpty ? 'a registered user' : match.fullName}',
        color: const Color(0xFF15803D),
      );
    }

    if (state.lookupError != null) {
      return _StatusLine(
        icon: const Icon(Icons.person_off_outlined,
            size: 16, color: AppColors.text2),
        text: state.lookupError!,
        color: AppColors.text2,
      );
    }

    if (state.lookedUpNumber != null) {
      return const _StatusLine(
        icon: Icon(Icons.person_off_outlined, size: 16, color: AppColors.text2),
        text: 'No account found. This will be filed as a guest report.',
        color: AppColors.text2,
      );
    }

    return const _StatusLine(
      icon: Icon(Icons.info_outline, size: 16, color: AppColors.text3),
      text: 'Pick a reporter above, or type the contact number and the system '
          'will check whether it belongs to a registered user.',
      color: AppColors.text3,
    );
  }

  Widget _questionRow({
    required String question,
    required bool? answer,
    required bool highlight,
    required ValueChanged<bool> onChanged,
    bool enabled = true,
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: highlight ? AppColors.error.withValues(alpha: 0.05) : null,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: highlight ? AppColors.error : AppColors.border,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                question,
                style: const TextStyle(fontSize: 14, color: AppColors.text1),
              ),
            ),
            const SizedBox(width: 12),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              emptySelectionAllowed: true,
              segments: const [
                ButtonSegment(value: true, label: Text('Yes')),
                ButtonSegment(value: false, label: Text('No')),
              ],
              selected: answer == null ? <bool>{} : {answer},
              // null disables the Yes / No buttons.
              onSelectionChanged: enabled
                  ? (s) {
                      if (s.isNotEmpty) onChanged(s.first);
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _decoration(String hint, {bool locked = false}) {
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
      fillColor: locked ? AppColors.dashBg : Colors.white,
      enabledBorder: border(AppColors.border),
      disabledBorder: border(AppColors.border),
      focusedBorder: border(AppColors.brand, 1.5),
      errorBorder: border(AppColors.error),
      focusedErrorBorder: border(AppColors.error, 1.5),
      errorStyle: const TextStyle(fontSize: 11.5),
    );
  }
}

// ─── Small widgets ─────────────────────────────────────────────────────────

/// "Confirm SMS Report Logging": the facts that matter, so the dispatcher
/// confirms what is about to be filed rather than answering a generic
/// question. Returns true for "Confirm & Save", false for "Edit".
class _ConfirmDialog extends StatelessWidget {
  final IngestSmsReportState state;
  final String agency;

  const _ConfirmDialog({required this.state, required this.agency});

  @override
  Widget build(BuildContext context) {
    final type = state.emergencyType;
    final routing = deriveSmsRouting(
      type,
      [for (final g in state.guidance) g.answer],
    );
    final priority = routing.priority;

    final match = state.matchedReporter;
    final contact = state.contactNumber.trim();
    final reporter = (match != null && match.fullName.trim().isNotEmpty)
        ? match.fullName.trim()
        : 'Guest ($contact)';

    final landmark = state.landmark.trim();
    final sentAt = state.reportedAt;
    final accuracy = state.accuracyMeters;
    final suspect = type == EmergencyType.police
        ? state.suspectDescription.trim()
        : '';
    final point = state.location;
    final coordinates = point == null
        ? ''
        : '${point.latitude.toStringAsFixed(7)}, '
            '${point.longitude.toStringAsFixed(7)}';

    final agencyLabel = agency;

    return AppDialogShell(
      title: 'Confirm SMS Report Logging',
      subtitle: 'Please check these details. Once saved, the report goes live '
          'on the dashboard.',
      icon: Icons.fact_check_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      onClose: () => Navigator.of(context).pop(false),
      actions: [
        DialogButton.secondary(
          label: 'Go Back and Edit',
          icon: Icons.edit_outlined,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        DialogButton(
          label: 'Confirm and Save Report',
          icon: Icons.check,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Report Summary',
            child: DialogFieldGrid(
              children: [
                DialogField(label: 'Reporter', value: reporter, emphasize: true),
                DialogField(label: 'Contact Number', value: contact),
                DialogField(
                  label: 'Type of Emergency',
                  value: type.label,
                  emphasize: true,
                ),
                DialogField(
                  label: 'Priority',
                  value: '${priorityLabel(priority)} priority',
                ),
                if (agencyLabel.isNotEmpty)
                  DialogField(label: 'Station', value: agencyLabel),
                // The answers add these services: each gets its own
                // response, routed to its nearest active station.
                if (routing.secondaryServices.isNotEmpty)
                  DialogField(
                    label: 'Other Services That Will Be Alerted',
                    value: routing.secondaryServices
                        .map((service) => service.label)
                        .join(', '),
                    wide: true,
                  ),
                DialogField(
                  label: 'Nearby Landmark',
                  value: landmark,
                  wide: true,
                ),
                DialogField(
                  label: 'Location (Latitude, Longitude)',
                  value: coordinates,
                ),
                if (accuracy != null)
                  DialogField(
                    label: 'Location Accuracy',
                    value: '±${accuracy.round()} m',
                  ),
                if (sentAt != null)
                  DialogField(
                    label: 'Date and Time Sent',
                    value: formatSmsDateTime(sentAt),
                  ),
                if (suspect.isNotEmpty)
                  DialogField(label: 'Suspect', value: suspect, wide: true),
              ],
            ),
          ),
          DialogSection(
            title: 'Safety Questions',
            child: Column(
              children: [
                for (final g in state.guidance)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            g.question,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 14,
                              height: 1.4,
                              color: AppColors.text1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Text(
                          g.answer == true ? 'Yes' : 'No',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text1,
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
}

/// "Is this the same incident?": shown when the reporter already has an open
/// report of this type close by. Returns true for "Same incident" (the new
/// details are added to that report), false for "New incident" (it is filed on
/// its own and never merged), and null when closed with the X (nothing filed).
class _SameIncidentDialog extends StatelessWidget {
  final ReportModel existing;

  const _SameIncidentDialog({required this.existing});

  @override
  Widget build(BuildContext context) {
    final landmark = existing.landmark.trim().isNotEmpty
        ? existing.landmark.trim()
        : existing.locationDescription.trim();

    return AppDialogShell(
      title: 'Same incident?',
      subtitle: 'This reporter already has an open ${existing.emergencyType.label} '
          'report nearby. Choosing "Same incident" adds these details to that '
          'report instead of filing a new one.',
      icon: Icons.merge_type,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        DialogButton.secondary(
          label: 'New Incident',
          icon: Icons.add_circle_outline,
          onPressed: () => Navigator.of(context).pop(false),
        ),
        DialogButton(
          label: 'Same Incident',
          icon: Icons.merge_type,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Earlier Report',
            child: DialogFieldGrid(
              children: [
                DialogField(
                  label: 'Reference Number',
                  value: existing.referenceNumber,
                  emphasize: true,
                ),
                DialogField(
                  label: 'Reported',
                  value: relativeTimeLabel(existing.createdAt, AppClock.realNow()),
                ),
                DialogField(
                  label: 'Priority',
                  value: '${priorityLabel(existing.priority)} priority',
                ),
                if (landmark.isNotEmpty)
                  DialogField(label: 'Nearby Landmark', value: landmark, wide: true),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Enter coordinates": one box for a "latitude, longitude" pair copied from
/// the text message. Pops the [LatLng] when it is readable and inside Angeles
/// City, otherwise explains what is wrong and stays open.
class _CoordinateEntryDialog extends StatefulWidget {
  /// The pin's current point, shown so it can be inspected and adjusted.
  final LatLng? initial;

  const _CoordinateEntryDialog({required this.initial});

  @override
  State<_CoordinateEntryDialog> createState() => _CoordinateEntryDialogState();
}

class _CoordinateEntryDialogState extends State<_CoordinateEntryDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();

    final point = widget.initial;

    _controller = TextEditingController(
      text: point == null
          ? ''
          : '${point.latitude.toStringAsFixed(7)}, '
              '${point.longitude.toStringAsFixed(7)}',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final pair = parseCoordinateEntry(_controller.text);

    if (pair == null) {
      setState(() => _error =
          'Enter the latitude and longitude, like 15.1613559, 120.5914015');
      return;
    }

    final point = LatLng(pair.latitude, pair.longitude);

    if (!AngelesCityBounds.contains(point)) {
      setState(() => _error = kOutsideAngelesCityMessage);
      return;
    }

    Navigator.of(context).pop(point);
  }

  @override
  Widget build(BuildContext context) {
    return AppDialogShell(
      title: 'Enter Coordinates',
      subtitle: 'Paste the latitude and longitude from the text message.',
      icon: Icons.pin_drop_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      onClose: () => Navigator.of(context).pop(),
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Move Pin',
          icon: Icons.check,
          onPressed: _submit,
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Latitude, Longitude',
            child: TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-+,;\s]')),
              ],
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                hintText: '15.1613559, 120.5914015',
                errorText: _error,
                errorMaxLines: 3,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  final Widget icon;
  final String text;
  final Color color;

  const _StatusLine({
    required this.icon,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 1), child: icon),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            softWrap: true,
            style: TextStyle(fontSize: 13.5, height: 1.35, color: color),
          ),
        ),
      ],
    );
  }
}
