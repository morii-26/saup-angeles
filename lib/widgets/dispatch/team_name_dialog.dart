import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/team_model.dart';
import '/providers/team_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/snackbar_helper.dart';
import '/viewmodels/team_viewmodel.dart';
import '/widgets/common/dialog_kit.dart';

/// Create a team ([team] null) or rename one. The department and station are
/// the dispatcher's own and are not editable.
class TeamNameDialog extends ConsumerStatefulWidget {
  final TeamModel? team;

  const TeamNameDialog({super.key, this.team});

  @override
  ConsumerState<TeamNameDialog> createState() => _TeamNameDialogState();
}

class _TeamNameDialogState extends ConsumerState<TeamNameDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;

  bool _submitAttempted = false;
  bool _isSubmitting = false;
  String? _error;

  bool get _isCreate => widget.team == null;

  @override
  void initState() {
    super.initState();

    _nameController = TextEditingController(text: widget.team?.teamName ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_submitAttempted) setState(() => _submitAttempted = true);

    if (!(_formKey.currentState?.validate() ?? false)) return;

    if (_isSubmitting) return;

    setState(() {
      _isSubmitting = true;
      _error = null;
    });

    final vm = ref.read(teamProvider.notifier);
    final name = _nameController.text;

    final error = _isCreate
        ? await vm.createTeam(name)
        : await vm.renameTeam(widget.team!.id, name);

    if (!mounted) return;

    if (error != null) {
      setState(() {
        _isSubmitting = false;
        _error = error;
      });

      return;
    }

    Navigator.of(context).pop();

    SnackbarHelper.showSuccess(
      context,
      _isCreate ? 'Team created.' : 'Team renamed.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppDialogShell(
      title: _isCreate ? 'Create Team' : 'Rename Team',
      subtitle: _isCreate
          ? 'Give the team a name. You can add responders and choose a '
              'leader after it is created.'
          : 'Choose a new name for this team.',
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
          label: _isCreate ? 'Create Team' : 'Save Name',
          busyLabel: _isCreate ? 'Creating…' : 'Saving…',
          icon: Icons.check,
          busy: _isSubmitting,
          onPressed: _submit,
        ),
      ],
      child: Form(
        key: _formKey,
        autovalidateMode: _submitAttempted
            ? AutovalidateMode.onUserInteraction
            : AutovalidateMode.disabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _nameController,
              enabled: !_isSubmitting,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              inputFormatters: AppInputFormatters.singleLine(),
              decoration: const InputDecoration(
                labelText: 'Team Name',
                hintText: 'Alpha Team',
                prefixIcon: Icon(Icons.groups_outlined),
                border: OutlineInputBorder(),
              ),
              validator: TeamViewModel.validateName,
              onFieldSubmitted: (_) => _submit(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              DialogCallout(tone: DialogTone.danger, message: _error!),
            ],
          ],
        ),
      ),
    );
  }
}
