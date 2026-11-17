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
import '/repositories/responder_assignment_repository.dart';
import '/utils/app_colors.dart';
import '/providers/available_responders_page_provider.dart';
import '/providers/responder_assignment_provider.dart';
import '/state/responder_assignment_state.dart';
import '/viewmodels/reports_viewmodel.dart';
import '/viewmodels/responder_assignment_viewmodel.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/dispatch/sub_leader_badge.dart';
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

  /// false = assign one responder (the original flow); true = assign a whole
  /// team through its leader.
  bool _teamMode = false;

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

    if (_teamMode) {
      final teamName = ref
          .read(teamsByIdProvider)[
              ref.read(responderAssignmentProvider).selectedTeamId]
          ?.teamName;

      try {
        await _vm.dispatchSelectedTeam(widget.report.reportID);

        navigator.pop();
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            content: Text(
              '${teamName == null ? 'The team was' : 'Team $teamName was'} '
              'assigned to ${widget.report.referenceNumber}. It appears on '
              "the leader's phone in a moment.",
            ),
          ),
        );
      } catch (_) {
        // Reason is in state.errorMessage, shown inline; dialog stays open.
      }

      return;
    }

    try {
      await _vm.dispatchSelected(widget.report.reportID);

      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 4),
          content: Text(
            '${withPartner ? 'Responder and partner officer were' : 'Responder was'} '
            'assigned to ${widget.report.referenceNumber}.',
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
          '${assignment.partnerId.isNotEmpty ? 'Their partner officer moves with them.' : ''}',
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
      await _vm.reassignToReport(
        assignment: assignment,
        toReportId: widget.report.reportID,
      );

      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 5),
          content: Text(
            '$name was reassigned from $fromLabel to $toLabel. '
            '$fromLabel is back to Pending.',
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(responderAssignmentProvider);
    final page = ref.watch(availableRespondersPageProvider);

    final canSubmit = (_teamMode
            ? state.selectedTeamId != null
            : state.selectedResponderId != null) &&
        !state.isSubmitting;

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
      title: _teamMode ? 'Assign a Team' : 'Assign a Responder',
      subtitle: _teamMode
          ? 'Choose the team that will respond to this report. The team '
              'leader owns the case on the mobile app.'
          : 'Choose who will respond to this report. Only responders who '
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
          label: _teamMode ? 'Assign Selected Team' : 'Assign Selected Responder',
          busyLabel: 'Assigning…',
          icon: Icons.check,
          busy: state.isSubmitting,
          onPressed: canSubmit ? _submit : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment<bool>(
                value: false,
                icon: Icon(Icons.person_outline, size: 18),
                label: Text('One Responder'),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: Icon(Icons.groups_outlined, size: 18),
                label: Text('Whole Team'),
              ),
            ],
            selected: {_teamMode},
            onSelectionChanged: state.isSubmitting
                ? null
                : (value) {
                    _vm.clearSelection();
                    setState(() => _teamMode = value.first);
                  },
          ),
          const SizedBox(height: 14),
          if (_teamMode) ...[
            _buildTeamList(state),
            const SizedBox(height: 20),
            _buildNoteSection(state),
            if (state.errorMessage != null) ...[
              const SizedBox(height: 16),
              DialogCallout(
                tone: DialogTone.danger,
                message: state.errorMessage!,
              ),
            ],
          ] else ...[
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
        ],
      ),
    );
  }

  /// "Whole Team": the dispatcher's teams. A team is sent through its leader,
  /// so only a team with a leader who is free right now can be picked; the
  /// others are listed greyed out with the reason. (The transaction checks
  /// the leader again, so a stale click cannot double-assign anyone.)
  Widget _buildTeamList(ResponderAssignmentState state) {
    final teams = ref.watch(teamProvider.select((s) => s.teams));
    final responders = ref.watch(dispatchProvider.select((s) => s.responders));
    final byId = {for (final r in responders) r.id: r};
    final freeLeaderIds = {for (final r in state.responders) r.id};

    if (teams.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 40, horizontal: 20),
        child: Center(
          child: Text(
            'There are no teams yet. Create one in the Responders tab, then '
            'add members and name a leader.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: AppColors.text2),
          ),
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: teams.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final team = teams[index];
        final selected = team.id == state.selectedTeamId;
        final leader = byId[team.teamLeaderID];

        String? blockedReason;

        if (!team.hasLeader) {
          blockedReason = 'No leader';
        } else if (!freeLeaderIds.contains(team.teamLeaderID)) {
          blockedReason = 'Leader busy or off duty';
        }

        final enabled = blockedReason == null && !state.isSubmitting;
        final freeMembers = team.memberIDs
            .where((id) => byId[id]?.isAvailable == true)
            .length;

        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: enabled ? () => _vm.selectTeam(team.id) : null,
          child: Opacity(
            opacity: blockedReason == null ? 1 : 0.55,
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
                              team.teamName,
                              softWrap: true,
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: AppColors.text1,
                              ),
                            ),
                            if (team.hasLeader)
                              const TeamLeaderBadge(compact: true),
                            if (team.hasSubLeader)
                              const SubLeaderBadge(compact: true),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (team.hasLeader)
                              'Leader ${leader?.fullName ?? 'unknown'}',
                            '${team.memberCount} '
                                '${team.memberCount == 1 ? 'member' : 'members'}',
                            '$freeMembers available',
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
                  Text(
                    blockedReason ?? 'Available',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: blockedReason == null
                          ? AppColors.success
                          : AppColors.warning,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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