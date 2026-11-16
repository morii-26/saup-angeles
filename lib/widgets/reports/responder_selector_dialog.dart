import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/enum/emergency_type.dart';
import '/enum/report_status.dart';
import '/models/active_assignment.dart';
import '/models/dispatch_note.dart';
import '/models/report_model.dart';
import '/providers/auth_provider.dart';
import '/providers/dispatch_provider.dart';
import '/providers/team_provider.dart';
import '/providers/vehicle_provider.dart';
import '/repositories/responder_assignment_repository.dart';
import '/utils/co_dispatch_crew.dart';
import '/utils/app_colors.dart';
import '/providers/available_responders_page_provider.dart';
import '/providers/responder_assignment_provider.dart';
import '/state/responder_assignment_state.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/viewmodels/responder_assignment_viewmodel.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/dispatch/team_leader_badge.dart';
import '/widgets/reports/responder_pagination_bar.dart';

/// Lists ONLY available responders (busy ones are filtered out at the
/// query, and the list is live, so someone dispatched by another dispatcher
/// disappears immediately), 10 per page with Previous/Next. The dispatch
/// transaction re-checks availability server-side, so a stale click can't
/// double-dispatch anyone.
class ResponderSelectorDialog extends ConsumerStatefulWidget {
  final ReportModel report;

  const ResponderSelectorDialog({super.key, required this.report});

  @override
  ConsumerState<ResponderSelectorDialog> createState() =>
      _ResponderSelectorDialogState();
}

class _ResponderSelectorDialogState
    extends ConsumerState<ResponderSelectorDialog> {
  late final ResponderAssignmentViewModel _vm;
  final _searchController = TextEditingController();
  final _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();

    // Grab the notifier now: `ref` can't be used inside dispose().
    _vm = ref.read(responderAssignmentProvider.notifier);

    // Providers can't be modified during the build phase, so start after
    // the first frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _vm.watchAvailableResponders();

      // Police dispatchers can also pair a partner officer. Started after
      // the call above, which resets the whole state.
      if (ref.read(currentDispatcherProvider)?.department ==
          EmergencyType.police) {
        _vm.watchAvailablePartners();
      }

      // Responders already on another incident, who can be moved here.
      _vm.watchReassignable();
    });
  }

  @override
  void dispose() {
    _vm.stopWatching();
    _searchController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    // Read before awaiting: a successful dispatch clears the selection.
    final withPartner =
        ref.read(responderAssignmentProvider).selectedPartnerId != null;

    try {
      final outcome = await _vm.dispatchSelected(widget.report.reportID);

      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          // Longer when someone was left behind: the dispatcher must read it.
          duration: Duration(seconds: outcome.skipped.isEmpty ? 4 : 8),
          content: Text(
            '${withPartner ? 'Responder and partner officer were' : 'Responder was'} '
            'assigned to ${widget.report.referenceNumber}.'
            '${_crewSummary(outcome)}',
          ),
        ),
      );
    } catch (_) {
      // The reason is in state.errorMessage and shown inline below; the
      // dialog stays open so the dispatcher can pick someone else.
    }
  }

  /// Moves a responder who is already on another report to this one, after
  /// the dispatcher confirms. Nothing is un-dispatched by hand: the
  /// transaction releases the old report and assigns this one together.
  Future<void> _reassign(ActiveAssignment assignment, String fromLabel) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final toLabel = widget.report.referenceNumber;
    final name = assignment.responderName.isEmpty
        ? 'The responder'
        : assignment.responderName;

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Reassign this responder?'),
        content: Text(
          'Move $name from $fromLabel to $toLabel?\n\n'
          '$fromLabel goes back to Pending with no responder'
          '${assignment.status == ReportStatus.dispatched ? ' (they are already en route)' : ''}. '
          '${assignment.partnerId.isNotEmpty ? 'Their partner officer' : ''}'
          '${assignment.partnerId.isNotEmpty && assignment.crewCount > 0 ? ' and ' : ''}'
          '${assignment.crewCount > 0 ? 'their vehicle crew' : ''}'
          '${assignment.partnerId.isNotEmpty || assignment.crewCount > 0 ? ' move with them.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Reassign'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final outcome = await _vm.reassignToReport(
        assignment: assignment,
        toReportId: widget.report.reportID,
      );

      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          duration: Duration(seconds: outcome.skipped.isEmpty ? 5 : 8),
          content: Text(
            '$name was reassigned from $fromLabel to $toLabel. '
            '$fromLabel is back to Pending.${_crewSummary(outcome)}',
          ),
        ),
      );
    } catch (_) {
      // Reason is in state.errorMessage, shown inline; the dialog stays open.
    }
  }

  /// "Reassign a responder already on another incident": every responder of
  /// the station who is accepted or en route on a different report, each
  /// with a Reassign here button.
  Widget _buildReassignSection(
    ResponderAssignmentState state,
    List<ActiveAssignment> assignments,
  ) {
    final referenceById = {
      for (final r in ref.watch(reportProvider.select((s) => s.reports)))
        r.reportID: r.referenceNumber,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Reassign From Another Incident',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.text1,
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'Responders already assigned or en route on another report. '
          'Moving one sends them here and puts their old report back to '
          'Pending. Responders already on scene are not listed.',
          softWrap: true,
          style: TextStyle(fontSize: 12, color: AppColors.text2),
        ),
        const SizedBox(height: 8),
        for (final a in assignments)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              decoration: BoxDecoration(
                color: AppColors.dashBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          a.responderName.isEmpty
                              ? 'Responder'
                              : a.responderName,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.text1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            '${a.status == ReportStatus.dispatched ? 'En route to' : 'Assigned to'} '
                                '${referenceById[a.reportId] ?? 'another report'}',
                            if (a.partnerName.isNotEmpty)
                              'Partner ${a.partnerName}',
                            if (a.crewCount > 0)
                              '+${a.crewCount} crew${a.vehicleName.isEmpty ? '' : ' (${a.vehicleName})'}',
                          ].join(' · '),
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.text2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: state.isSubmitting
                        ? null
                        : () => _reassign(
                              a,
                              referenceById[a.reportId] ?? 'their current report',
                            ),
                    child: const Text('Reassign here'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// The vehicle crew part of the success message ('' for a solo dispatch).
  String _crewSummary(DispatchOutcome outcome) {
    final names = outcome.coResponderNames.where((n) => n.isNotEmpty).toList();

    final sent = names.isEmpty
        ? ''
        : ' ${names.join(', ')} ${names.length == 1 ? 'was' : 'were'} sent '
            'with them (${outcome.vehicleName}).';

    final left = outcome.skipped.isEmpty
        ? ''
        : ' Not sent: ${outcome.skipped.map((s) => '${s.name} (${s.reason})').join(', ')}.';

    return '$sent$left';
  }

  /// Shown once a responder is picked: who from their vehicle goes with
  /// them. Same rules as the dispatch transaction, which has the last word.
  Widget _buildCrewPreview(CrewPreview crew) {
    final going = crew.going.map((r) => r.fullName).join(', ');
    final held = crew.held
        .map((h) => '${h.responder.fullName} (${h.reason})')
        .join(', ');

    return DialogCallout(
      tone: DialogTone.info,
      icon: Icons.local_shipping_outlined,
      title: 'Vehicle crew is dispatched together',
      message: [
        crew.vehicle.label,
        going.isEmpty
            ? 'No one else on this vehicle is available.'
            : 'Also dispatched: $going.',
        if (held.isNotEmpty) 'Not dispatched: $held.',
      ].join('\n'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(responderAssignmentProvider);
    final page = ref.watch(availableRespondersPageProvider);

    final selected = state.responders
        .where((r) => r.id == state.selectedResponderId)
        .firstOrNull;

    final crew = selected == null
        ? null
        : previewCrew(
            primary: selected,
            vehicle: ref.watch(vehiclesByIdProvider)[selected.assignedVehicleID],
            responders:
                ref.watch(dispatchProvider.select((s) => s.responders)),
          );

    final canSubmit = state.selectedResponderId != null && !state.isSubmitting;

    // Not the report being assigned (nobody is "moved" onto their own report).
    final reassignable = state.assignments
        .where((a) => a.reportId != widget.report.reportID)
        .toList();

    final isPolice = ref.watch(
      currentDispatcherProvider.select(
        (d) => d?.department == EmergencyType.police,
      ),
    );

    // The selection survives paging. If it's on another page, say who it is
    // so the dispatcher isn't submitting someone they can't see.
    final selectedOffPage = state.selectedResponderId != null &&
        !page.items.any((r) => r.id == state.selectedResponderId);
    final selectedName = selectedOffPage
        ? state.responders
            .where((r) => r.id == state.selectedResponderId)
            .map((r) => r.fullName)
            .firstOrNull
        : null;

    return AppDialogShell(
      title: 'Assign a Responder',
      subtitle: 'Choose who will respond to this report. Only responders who '
          'are available right now are shown.',
      referenceNumber: widget.report.referenceNumber,
      badges: [
        DialogStatusBadge(
          label: '${state.responders.length} available',
          tone: state.responders.isEmpty
              ? DialogTone.warning
              : DialogTone.success,
        ),
      ],
      icon: Icons.local_shipping_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !state.isSubmitting,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: state.isSubmitting
              ? null
              : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Assign Selected Responder',
          busyLabel: 'Assigning…',
          icon: Icons.check,
          busy: state.isSubmitting,
          onPressed: canSubmit ? _submit : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _searchController,
            onChanged: _vm.setSearchQuery,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search by name, responder ID or team name',
              prefixIcon: const Icon(Icons.search, size: 20),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _buildList(state, page),
          if (page.totalItems > 0) ...[
            const SizedBox(height: 8),
            ResponderPaginationBar(
              page: page,
              onPrevious: () => _vm.setPage(page.currentPage - 1),
              onNext: () => _vm.setPage(page.currentPage + 1),
            ),
          ],
          // Responders busy on another incident, movable to this one
          if (reassignable.isNotEmpty) ...[
            const SizedBox(height: 20),
            _buildReassignSection(state, reassignable),
          ],
          // Selected responder living on another page
          if (selectedName != null) ...[
            const SizedBox(height: 10),
            Text(
              'Selected: $selectedName (on another page)',
              softWrap: true,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.text1,
              ),
            ),
          ],
          // Vehicle co-dispatch preview
          if (crew != null && (crew.going.isNotEmpty || crew.held.isNotEmpty)) ...[
            const SizedBox(height: 16),
            _buildCrewPreview(crew),
          ],
          // Buddy system: optional partner officer (police only)
          if (isPolice) ...[
            const SizedBox(height: 20),
            _buildPartnerSection(state),
          ],
          // Optional instructions, saved on the response with the assignment.
          const SizedBox(height: 20),
          _buildNoteSection(state),
          // Inline error
          if (state.errorMessage != null) ...[
            const SizedBox(height: 16),
            DialogCallout(
              tone: DialogTone.danger,
              message: state.errorMessage!,
            ),
          ],
        ],
      ),
    );
  }

  /// "Dispatch Notes / Instructions": free text for the responder (gate to
  /// use, floor, who to ask for...). Saved to the response document when the
  /// dispatcher confirms, so the responder sees it straight away.
  Widget _buildNoteSection(ResponderAssignmentState state) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Dispatch Notes / Instructions (Optional)',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: AppColors.text1,
          ),
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _noteController,
          enabled: !state.isSubmitting,
          onChanged: _vm.setDispatchNote,
          minLines: 3,
          maxLines: 6,
          maxLength: DispatchNote.maxLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            isDense: true,
            alignLabelWithHint: true,
            hintText: 'Tell the responder anything they need to know, for '
                'example which entrance to use or who to ask for.',
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        const SizedBox(height: 2),
        const Text(
          'The responder, your station and Super Admins can read this on '
          'the report.',
          softWrap: true,
          style: TextStyle(fontSize: 12, color: AppColors.text2),
        ),
      ],
    );
  }

  /// "Assigned Partner / Buddy": optional dropdown of the station's free
  /// partner officers. Selecting nothing dispatches the responder solo.
  Widget _buildPartnerSection(ResponderAssignmentState state) {
    // Only a value that is still in the list may be shown by the dropdown.
    final selected = state.partners.any((p) => p.id == state.selectedPartnerId)
        ? state.selectedPartnerId
        : null;

    return Padding(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Partner Officer (Optional)',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
            ),
          ),
          const SizedBox(height: 6),
          InputDecorator(
            decoration: InputDecoration(
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              prefixIcon: const Icon(Icons.people_outline, size: 18),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String?>(
                value: selected,
                isExpanded: true,
                hint: Text(
                  state.partners.isEmpty
                      ? 'No partner officers are available right now'
                      : 'No partner officer (send the responder alone)',
                  style: const TextStyle(fontSize: 14),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      'No partner officer (send the responder alone)',
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
                  for (final partner in state.partners)
                    DropdownMenuItem<String?>(
                      value: partner.id,
                      child: Text(
                        [
                          partner.partnerLabel,
                          if (partner.badgeNumber.isNotEmpty)
                            'Badge ${partner.badgeNumber}',
                          if (partner.unit.isNotEmpty) partner.unit,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                ],
                onChanged: state.isSubmitting || state.partners.isEmpty
                    ? null
                    : _vm.selectPartner,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(
    ResponderAssignmentState state,
    ResponderPage page,
  ) {
    if (state.isLoading && state.responders.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (page.totalItems == 0) {
      final searching = state.searchQuery.trim().isNotEmpty;

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        child: Center(
          child: Text(
            searching
                ? 'No available responder matches your search.'
                : 'No responders are available right now. Try again in a moment.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, color: AppColors.text2),
          ),
        ),
      );
    }

    final responders = page.items;
    final teamsById = ref.watch(teamsByIdProvider);

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: responders.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final responder = responders[index];
        final selected = responder.id == state.selectedResponderId;

        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: state.isSubmitting
              ? null
              : () => _vm.selectResponder(responder.id),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.brand.withAlpha(24)
                  : AppColors.dashBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: selected ? AppColors.brand : AppColors.border,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                  size: 18,
                  color: selected ? AppColors.brand : AppColors.text3,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          Text(
                            responder.fullName,
                            softWrap: true,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.text1,
                            ),
                          ),
                          if (responder.isTeamLeader)
                            const TeamLeaderBadge(compact: true),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          responder.responderCode,
                          responder.role.displayName,
                          if (teamsById[responder.teamID] != null)
                            'Team ${teamsById[responder.teamID]!.teamName}',
                          responder.contactNumber,
                        ].where((part) => part.trim().isNotEmpty).join(' · '),
                        softWrap: true,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.text2,
                        ),
                      ),
                    ],
                  ),
                ),
                const Text(
                  'Available',
                  style: TextStyle(fontSize: 12, color: AppColors.success, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}