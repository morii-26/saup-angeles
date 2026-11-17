import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/models/team_model.dart';
import '/providers/dispatch_provider.dart';
import '/providers/team_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';
import 'sub_leader_badge.dart';
import 'team_leader_badge.dart';
import 'team_name_dialog.dart';

/// One team's roster: who is on it, who leads it, and the controls to add
/// and remove members, name the leader, rename or delete the team.
///
/// Opened from the Teams section. It follows the live team, so a change from
/// another dispatcher shows up here without reopening.
class TeamRosterDialog extends ConsumerStatefulWidget {
  final String teamId;

  const TeamRosterDialog({super.key, required this.teamId});

  @override
  ConsumerState<TeamRosterDialog> createState() => _TeamRosterDialogState();
}

class _TeamRosterDialogState extends ConsumerState<TeamRosterDialog> {
  String? _pickedId;
  String? _error;

  /// Runs one team change, shows its error inline, and a snackbar on success.
  Future<bool> _run(Future<String?> Function() action, {String? success}) async {
    setState(() => _error = null);

    final error = await action();

    if (!mounted) return false;

    if (error != null) {
      setState(() => _error = error);

      return false;
    }

    if (success != null) SnackbarHelper.showSuccess(context, success);

    return true;
  }

  Future<void> _addPicked(TeamModel team) async {
    final id = _pickedId;

    if (id == null) return;

    final ok = await _run(
      () => ref
          .read(teamProvider.notifier)
          .assignResponder(id, teamId: team.id),
      success: 'Added to ${team.teamName}.',
    );

    if (ok && mounted) setState(() => _pickedId = null);
  }

  Future<void> _delete(TeamModel team) async {
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete this team?',
      message: '"${team.teamName}" will be deleted and its '
          '${team.memberCount} ${team.memberCount == 1 ? 'member is' : 'members are'} '
          'left without a team. The responders themselves are not deleted.',
      confirmLabel: 'Yes, Delete Team',
      cancelLabel: 'No, Keep Team',
      tone: DialogTone.danger,
    );

    if (!confirmed || !mounted) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final error = await ref.read(teamProvider.notifier).deleteTeam(team.id);

    if (!mounted) return;

    if (error != null) {
      setState(() => _error = error);

      return;
    }

    navigator.pop();
    messenger.showSnackBar(
      SnackBar(content: Text('"${team.teamName}" was deleted.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final team = ref.watch(teamsByIdProvider)[widget.teamId];

    if (team == null) {
      return AppDialogShell(
        title: 'Team',
        icon: Icons.groups_outlined,
        size: AppDialogSize.standard,
        actions: [
          DialogButton.quiet(
            label: 'Close',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
        child: const Text('This team no longer exists.'),
      );
    }

    final busy = ref.watch(teamProvider.select((s) => s.isBusy));
    final teamsById = ref.watch(teamsByIdProvider);
    final responders = ref.watch(dispatchProvider.select((s) => s.responders));
    final byId = {for (final r in responders) r.id: r};

    final eligible = ref
        .watch(teamEligibleRespondersProvider)
        .where((r) => !team.hasMember(r.id))
        .toList();

    final picked = eligible.any((r) => r.id == _pickedId) ? _pickedId : null;
    final pickedResponder =
        eligible.where((r) => r.id == picked).firstOrNull;
    final pickedFrom = pickedResponder == null
        ? null
        : teamsById[pickedResponder.teamID]?.teamName;

    return AppDialogShell(
      title: team.teamName,
      subtitle: 'Team roster',
      icon: Icons.groups_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.wide,
      badges: [
        DialogStatusBadge(
          label: '${team.memberCount} '
              '${team.memberCount == 1 ? 'member' : 'members'}',
          tone: DialogTone.info,
        ),
        if (team.hasLeader)
          const DialogStatusBadge(
            label: 'Has a leader',
            tone: DialogTone.warning,
            icon: Icons.military_tech,
          )
        else
          const DialogStatusBadge(label: 'No leader', tone: DialogTone.neutral),
        if (team.hasSubLeader)
          const DialogStatusBadge(
            label: 'Has a sub leader',
            tone: DialogTone.info,
            icon: Icons.shield_outlined,
          ),
      ],
      actions: [
        DialogButton.quiet(
          label: 'Close',
          onPressed: () => Navigator.of(context).pop(),
        ),
        DialogButton.secondary(
          label: 'Rename',
          icon: Icons.edit_outlined,
          onPressed: busy
              ? null
              : () => showAppDialog<void>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => TeamNameDialog(team: team),
                  ),
        ),
        DialogButton.secondary(
          label: 'Delete Team',
          icon: Icons.delete_outline,
          tone: DialogTone.danger,
          onPressed: busy ? null : () => _delete(team),
        ),
      ],
      child: DialogSections(
        children: [
          DialogSection(
            title: 'Members',
            icon: Icons.people_outline,
            description: 'Only a responder marked as Team Leader (in their '
                'profile) can be named the leader. The sub leader is any '
                'other member; the team leader can hand them parts of a '
                'case from the mobile app.',
            child: team.memberIDs.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'No members yet. Add responders below.',
                      style: TextStyle(color: AppColors.text2),
                    ),
                  )
                : Column(
                    children: [
                      for (final id in team.memberIDs)
                        _memberRow(team, id, byId[id], busy),
                    ],
                  ),
          ),
          DialogSection(
            title: 'Add a Responder',
            icon: Icons.person_add_alt_1_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (eligible.isEmpty)
                  const Text(
                    'Every active responder at your station is already on '
                    'this team.',
                    style: TextStyle(color: AppColors.text2),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: InputDecorator(
                          decoration: const InputDecoration(
                            isDense: true,
                            prefixIcon: Icon(Icons.person_outline, size: 18),
                            border: OutlineInputBorder(),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              value: picked,
                              isExpanded: true,
                              isDense: true,
                              hint: const Text('Choose a responder'),
                              items: [
                                for (final r in eligible)
                                  DropdownMenuItem<String>(
                                    value: r.id,
                                    child: Text(
                                      _pickerLabel(r, teamsById),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                              ],
                              onChanged: busy
                                  ? null
                                  : (id) => setState(() => _pickedId = id),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      DialogButton(
                        label: pickedFrom == null ? 'Add' : 'Move Here',
                        busyLabel: 'Saving…',
                        icon: Icons.add,
                        busy: busy,
                        onPressed: picked == null ? null : () => _addPicked(team),
                      ),
                    ],
                  ),
                if (pickedFrom != null) ...[
                  const SizedBox(height: 10),
                  DialogCallout(
                    tone: DialogTone.warning,
                    message: '${pickedResponder!.fullName} is in '
                        '"$pickedFrom". Adding them here moves them out of '
                        'that team.',
                  ),
                ],
              ],
            ),
          ),
          if (_error != null)
            DialogCallout(tone: DialogTone.danger, message: _error!),
        ],
      ),
    );
  }

  String _pickerLabel(ResponderModel r, Map<String, TeamModel> teamsById) {
    final inTeam = teamsById[r.teamID]?.teamName;

    return [
      r.fullName,
      if (r.responderCode.isNotEmpty) r.responderCode,
      r.role.displayName,
      if (r.isTeamLeader) 'Team Leader',
      if (inTeam != null) 'in $inTeam',
    ].join(' · ');
  }

  Widget _memberRow(
    TeamModel team,
    String memberId,
    ResponderModel? responder,
    bool busy,
  ) {
    final vm = ref.read(teamProvider.notifier);
    final isLeader = team.isLeader(memberId);
    final isSubLeader = team.isSubLeader(memberId);
    final canLead =
        responder != null && responder.isTeamLeader && responder.isActive;
    // Any active member except the leader can be the sub leader.
    final canSub = responder != null && responder.isActive && !isLeader;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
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
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      responder?.fullName ?? 'Unknown responder',
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.text1,
                      ),
                    ),
                    if (isLeader) const TeamLeaderBadge(compact: true),
                    if (isSubLeader) const SubLeaderBadge(compact: true),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  responder == null
                      ? 'This profile could not be found.'
                      : [
                          responder.responderCode,
                          responder.role.displayName,
                          responder.contactNumber,
                          if (!responder.isActive) 'Inactive',
                        ].where((p) => p.trim().isNotEmpty).join(' · '),
                  style: const TextStyle(fontSize: 12.5, color: AppColors.text2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isLeader)
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () => _run(
                        () => vm.setTeamLeader(team.id, null),
                        success: 'Team leader cleared.',
                      ),
              icon: const Icon(Icons.military_tech_outlined, size: 16),
              label: const Text('Remove as Leader'),
            )
          else
            Tooltip(
              message: canLead
                  ? 'Make ${responder!.fullName} the team leader'
                  : 'Only an active responder marked as Team Leader can lead '
                      'a team. Edit the responder to turn it on.',
              child: TextButton.icon(
                onPressed: busy || !canLead
                    ? null
                    : () => _run(
                          () => vm.setTeamLeader(team.id, memberId),
                          success: '${responder!.fullName} now leads '
                              '${team.teamName}.',
                        ),
                icon: const Icon(Icons.military_tech_outlined, size: 16),
                label: const Text('Make Leader'),
              ),
            ),
          if (isSubLeader)
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () => _run(
                        () => vm.setSubLeader(team.id, null),
                        success: 'Sub leader cleared.',
                      ),
              icon: const Icon(Icons.shield_outlined, size: 16),
              label: const Text('Remove as Sub Leader'),
            )
          else if (!isLeader)
            Tooltip(
              message: canSub
                  ? 'Make ${responder!.fullName} the sub leader'
                  : 'Only an active member can be the sub leader.',
              child: TextButton.icon(
                onPressed: busy || !canSub
                    ? null
                    : () => _run(
                          () => vm.setSubLeader(team.id, memberId),
                          success: '${responder!.fullName} is now the sub '
                              'leader of ${team.teamName}.',
                        ),
                icon: const Icon(Icons.shield_outlined, size: 16),
                label: const Text('Make Sub Leader'),
              ),
            ),
          IconButton(
            tooltip: 'Remove from team',
            onPressed: busy
                ? null
                : () => _run(
                      () => vm.assignResponder(memberId),
                      success: 'Removed from ${team.teamName}.',
                    ),
            icon: const Icon(Icons.person_remove_outlined),
          ),
        ],
      ),
    );
  }
}
