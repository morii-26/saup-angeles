import 'package:flutter/material.dart';

import '/models/admin/admin_privilege.dart';
import '/utils/app_colors.dart';

/// Grouped privilege checkboxes for a Super Admin sub-role account.
///
/// Each group has a header checkbox that selects or clears the whole group
/// (it shows a dash while only some of the group is selected), and every
/// privilege has its own checkbox with a one-line explanation. Dashboard and
/// Profile are listed as always included, because every account has them.
///
/// The picker holds no state of its own: it shows [selected] and reports
/// every change through [onChanged] with a new set.
class PrivilegePicker extends StatelessWidget {
  const PrivilegePicker({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
    this.errorText,
  });

  final Set<AdminPrivilege> selected;
  final ValueChanged<Set<AdminPrivilege>> onChanged;
  final bool enabled;

  /// Shown under the groups, e.g. "Choose at least one privilege".
  final String? errorText;

  void _toggleGroup(AdminPrivilegeGroup group) {
    final members = group.privileges;
    final all = members.every(selected.contains);
    final next = {...selected};

    if (all) {
      next.removeAll(members);
    } else {
      next.addAll(members);
    }

    onChanged(next);
  }

  void _toggle(AdminPrivilege privilege, bool value) {
    final next = {...selected};

    if (value) {
      next.add(privilege);
    } else {
      next.remove(privilege);
    }

    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final count = selected.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              '$count of ${AdminPrivilege.values.length} privileges selected',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.text2,
              ),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: !enabled || count == AdminPrivilege.values.length
                      ? null
                      : () => onChanged({...AdminPrivilege.values}),
                  child: const Text('Select all'),
                ),
                TextButton(
                  onPressed: !enabled || count == 0
                      ? null
                      : () => onChanged(<AdminPrivilege>{}),
                  child: const Text('Clear'),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 6),
        for (final group in AdminPrivilegeGroup.values) ...[
          _GroupCard(
            group: group,
            selected: selected,
            enabled: enabled,
            onToggleGroup: () => _toggleGroup(group),
            onToggle: _toggle,
          ),
          const SizedBox(height: 12),
        ],
        const _AlwaysIncluded(),
        if (errorText != null) ...[
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.error_outline, size: 16, color: AppColors.error),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  errorText!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.error,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.group,
    required this.selected,
    required this.enabled,
    required this.onToggleGroup,
    required this.onToggle,
  });

  final AdminPrivilegeGroup group;
  final Set<AdminPrivilege> selected;
  final bool enabled;
  final VoidCallback onToggleGroup;
  final void Function(AdminPrivilege privilege, bool value) onToggle;

  @override
  Widget build(BuildContext context) {
    final members = group.privileges;
    final chosen = members.where(selected.contains).length;
    final all = chosen == members.length;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: chosen == 0 ? AppColors.border : AppColors.active,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            onTap: enabled ? onToggleGroup : null,
            child: Container(
              padding: const EdgeInsets.fromLTRB(8, 8, 14, 8),
              decoration: const BoxDecoration(
                color: AppColors.tableHeaderBg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
              ),
              child: Row(
                children: [
                  Checkbox(
                    tristate: true,
                    // true = whole group, null = some of it (a dash).
                    value: all ? true : (chosen == 0 ? false : null),
                    onChanged: enabled ? (_) => onToggleGroup() : null,
                  ),
                  Icon(group.icon, size: 18, color: AppColors.slateLight),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.label,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text1,
                          ),
                        ),
                        Text(
                          group.description,
                          softWrap: true,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.text2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$chosen/${members.length}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: chosen == 0 ? AppColors.text3 : AppColors.active,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          for (final privilege in members)
            CheckboxListTile(
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: const EdgeInsets.only(left: 36, right: 14),
              value: selected.contains(privilege),
              onChanged: enabled ? (v) => onToggle(privilege, v ?? false) : null,
              title: Text(
                privilege.label,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.text1,
                ),
              ),
              subtitle: Text(
                privilege.description,
                softWrap: true,
                style: const TextStyle(fontSize: 12, color: AppColors.text2),
              ),
            ),
        ],
      ),
    );
  }
}

/// Dashboard and Profile belong to every account: shown so nobody wonders
/// whether they have to be ticked.
class _AlwaysIncluded extends StatelessWidget {
  const _AlwaysIncluded();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.dashBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.border),
      ),
      child: const Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Icon(Icons.lock_outline, size: 16, color: AppColors.text2),
          Text(
            'Always included for every account:',
            style: TextStyle(fontSize: 12.5, color: AppColors.text2),
          ),
          _FixedChip('Dashboard'),
          _FixedChip('Profile'),
        ],
      ),
    );
  }
}

class _FixedChip extends StatelessWidget {
  const _FixedChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.slateLight,
        ),
      ),
    );
  }
}
