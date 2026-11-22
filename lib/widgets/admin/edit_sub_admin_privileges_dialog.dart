import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/models/admin/admin_privilege.dart';
import '/models/admin/sub_admin_account_model.dart';
import '/providers/admin/sub_admin_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/privilege_picker.dart';
import '/widgets/common/app_dialog.dart';
import '/widgets/common/dialog_kit.dart';

/// Opens the privilege editor for [account]. Resolves with true when the
/// privileges were saved.
Future<bool?> showEditSubAdminPrivilegesDialog(
  BuildContext context, {
  required SubAdminAccount account,
}) {
  return showAppDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => EditSubAdminPrivilegesDialog(account: account),
  );
}

class EditSubAdminPrivilegesDialog extends ConsumerStatefulWidget {
  const EditSubAdminPrivilegesDialog({super.key, required this.account});

  final SubAdminAccount account;

  @override
  ConsumerState<EditSubAdminPrivilegesDialog> createState() =>
      _EditSubAdminPrivilegesDialogState();
}

class _EditSubAdminPrivilegesDialogState
    extends ConsumerState<EditSubAdminPrivilegesDialog> {
  late Set<AdminPrivilege> _privileges = {...widget.account.privileges};
  String? _error;
  bool _submitAttempted = false;

  bool get _changed {
    final original = widget.account.privileges;

    return _privileges.length != original.length ||
        !_privileges.containsAll(original);
  }

  Future<void> _save() async {
    if (_privileges.isEmpty) {
      setState(() => _submitAttempted = true);

      return;
    }

    setState(() => _error = null);

    final problem = await ref
        .read(subAdminProvider.notifier)
        .updatePrivileges(widget.account, _privileges);

    if (!mounted) return;

    if (problem != null) {
      setState(() => _error = problem);

      return;
    }

    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final busy = ref.watch(
      subAdminProvider.select((s) => s.busyUids.contains(account.uid)),
    );

    return AppDialogShell(
      title: 'Edit Privileges',
      subtitle: account.loginCode.isEmpty
          ? account.fullName
          : '${account.fullName} · ${account.loginCode}',
      icon: Icons.tune_outlined,
      iconColor: AppColors.active,
      size: AppDialogSize.wide,
      closeEnabled: !busy,
      actions: [
        DialogButton.quiet(
          label: 'Cancel',
          onPressed: busy ? null : () => Navigator.of(context).pop(false),
        ),
        DialogButton(
          label: 'Save Privileges',
          busyLabel: 'Saving…',
          icon: Icons.save_outlined,
          busy: busy,
          onPressed: _changed ? _save : null,
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_error != null) ...[
            DialogCallout(
              tone: DialogTone.danger,
              title: 'The privileges could not be saved',
              message: _error!,
            ),
            const SizedBox(height: 20),
          ],
          DialogFieldGrid(
            minColumnWidth: 200,
            children: [
              DialogField(label: 'Email', value: account.email),
              DialogField(label: 'Contact Number', value: account.contactNumber),
            ],
          ),
          const SizedBox(height: 20),
          PrivilegePicker(
            selected: _privileges,
            enabled: !busy,
            errorText: _submitAttempted && _privileges.isEmpty
                ? 'Choose at least one privilege. To end this account '
                    'instead, remove it from the list.'
                : null,
            onChanged: (next) => setState(() => _privileges = next),
          ),
        ],
      ),
    );
  }
}
