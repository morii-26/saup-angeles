import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/responder_model.dart';
import '/providers/team_provider.dart';
import '/utils/app_colors.dart';
import '/utils/snackbar_helper.dart';
import '/widgets/common/dialog_kit.dart';

/// "Assign to Team" from the Responder table: put one responder in a team,
/// move them to another, or take them out of their team.
class AssignTeamDialog extends ConsumerStatefulWidget {
  final ResponderModel responder;

  const AssignTeamDialog({super.key, required this.responder});

  @override
  ConsumerState<AssignTeamDialog> createState() => _AssignTeamDialogState();
}

class _AssignTeamDialogState extends ConsumerState<AssignTeamDialog> {
  late String? _selected;

  bool _isSubmitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();

    _selected =
        widget.responder.teamID.isEmpty ? null : widget.responder.teamID;
  }

  Future<void> _save() async {
    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final teamsById = ref.read(teamsByIdProvider);

    final error = await ref
        .read(teamProvider.notifier)
        .assignResponder(widget.responder.id, teamId: _selected);

    if (!mounted) return;

    if (error != null) {
      setState(() {
        _isSubmitting = false;
        _error = error;
      });

      return;
    }

    final name = widget.responder.fullName;
    final message = _selected == null
        ? '$name was removed from their team.'
        : '$name is now in ${teamsById[_selected]?.teamName ?? 'the team'}.';

    Navigator.of(context).pop();

    SnackbarHelper.showSuccess(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final teams = ref.watch(teamProvider.select((s) => s.teams));
    final teamsById = ref.watch(teamsByIdProvider);

    final currentId = widget.responder.teamID;
    final currentName = teamsById[currentId]?.teamName;

    // A stale or deleted team must not be offered as the current value.
    final value = teams.any((t) => t.id == _selected) ? _selected : null;

    final unchanged = (value ?? '') == currentId;

    return AppDialogShell(
      title: 'Assign to Team',
      subtitle: widget.responder.fullName,
      icon: Icons.groups_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.standard,
      closeEnabled: !_isSubmitting,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
        ),
        DialogButton(
          label: 'Save',
          busyLabel: 'Saving…',
          icon: Icons.check,
          busy: _isSubmitting,
          onPressed: unchanged ? null : _save,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DialogCallout(
            tone: DialogTone.info,
            icon: Icons.info_outline,
            title: 'Current team',
            message: currentId.isEmpty
                ? 'Not in a team yet.'
                : '${currentName ?? 'A team that no longer exists'}. Choosing '
                    'another team moves them: they are removed from this one.',
          ),
          const SizedBox(height: 18),
          if (teams.isEmpty)
            const DialogCallout(
              tone: DialogTone.warning,
              message: 'No teams exist yet. Create a team first.',
            )
          else
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Team',
                prefixIcon: Icon(Icons.groups_outlined),
                border: OutlineInputBorder(),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String?>(
                  value: value,
                  isExpanded: true,
                  isDense: true,
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('No team'),
                    ),
                    for (final team in teams)
                      DropdownMenuItem<String?>(
                        value: team.id,
                        child: Text(
                          '${team.teamName} · ${team.memberCount} '
                          '${team.memberCount == 1 ? 'member' : 'members'}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _isSubmitting
                      ? null
                      : (id) => setState(() => _selected = id),
                ),
              ),
            ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            DialogCallout(tone: DialogTone.danger, message: _error!),
          ],
        ],
      ),
    );
  }
}
