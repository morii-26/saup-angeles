import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '/providers/admin/super_admin_security_provider.dart';
import '/utils/app_colors.dart';
import '/views/admin/force_password_change_page.dart';
import '/views/admin/super_admin_dashboard.dart';

/// What a signed-in Super Admin sees: the forced password change while the
/// emailed password is still in use, otherwise the dashboard with a warning
/// bar on top whenever a handover of the account is scheduled.
class SuperAdminShell extends ConsumerWidget {
  const SuperAdminShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final security = ref.watch(superAdminSecurityProvider);

    return security.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      // If the security fields cannot be read, do not lock the admin out;
      // firestore.rules still protect the data.
      error: (_, _) => const SuperAdminDashboardPage(),
      data: (state) {
        if (state != null && state.mustChangePassword) {
          return const ForcePasswordChangePage();
        }

        final pending = state?.pendingHandover;

        if (pending == null) return const SuperAdminDashboardPage();

        return Column(
          children: [
            _HandoverBanner(pending: pending),
            const Expanded(child: SuperAdminDashboardPage()),
          ],
        );
      },
    );
  }
}

class _HandoverBanner extends ConsumerStatefulWidget {
  const _HandoverBanner({required this.pending});

  final PendingHandover pending;

  @override
  ConsumerState<_HandoverBanner> createState() => _HandoverBannerState();
}

class _HandoverBannerState extends ConsumerState<_HandoverBanner> {
  bool _busy = false;

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel the handover?'),
        content: const Text(
          'You stay the Super Admin and the new account is not created. Your '
          'recovery contact is told. If you do not trust them, change the '
          'recovery contact in your profile afterwards.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it scheduled'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel handover'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);

    String? problem;

    try {
      await ref.read(superAdminSecurityActionsProvider).cancelHandover();
    } on SecurityActionException catch (e) {
      problem = e.message;
    }

    if (!mounted) return;

    setState(() => _busy = false);

    if (problem != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(problem), behavior: SnackBarBehavior.floating),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = widget.pending;
    final when = DateFormat('MMM d, h:mm a').format(pending.executeAt);

    return Material(
      color: AppColors.priorityHighBg,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded,
                  size: 20, color: AppColors.error),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  pending.executing
                      ? 'The Super Admin account is being handed to '
                          '${pending.newFullName} right now.'
                      : 'Your recovery contact scheduled a handover of this '
                          'Super Admin account to ${pending.newFullName} '
                          '(${pending.newEmail}) for $when. Your access ends '
                          'then. If you are still the Super Admin, cancel it.',
                  softWrap: true,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: AppColors.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!pending.executing) ...[
                const SizedBox(width: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.error,
                  ),
                  onPressed: _busy ? null : _cancel,
                  child: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Cancel handover'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
