import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/admin/admin_access_provider.dart';
import '/providers/auth_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/super_admin_security_section.dart';
import '/widgets/common/sign_out_dialog.dart';
import '/widgets/common/user_avatar.dart';

/// Same layout as the dispatcher's Profile tab (avatar, details, status,
/// sign out), for the Super Admin account.
class SuperAdminProfileView extends ConsumerWidget {
  const SuperAdminProfileView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final admin = authState.admin;
    final isPrimary = ref.watch(adminAccessProvider).isPrimary;
    final roleLabel = isPrimary ? 'Super Admin' : 'Sub-Role Admin';

    if (authState.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (admin == null) {
      return const Center(child: Text('Account data not found.'));
    }

    return Container(
      color: AppColors.dashboardBackground,
      // Top-aligned: the card starts under the header and scrolls with the
      // page, instead of floating in the middle of a tall window.
      child: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 550),
            margin: const EdgeInsets.all(30),
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                const UserAvatar(photoUrl: null, radius: 55),
                const SizedBox(height: 20),
                Text(
                  admin.fullName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  roleLabel,
                  style: const TextStyle(color: AppColors.text2),
                ),
                const SizedBox(height: 35),
                _infoTile(Icons.person_outline, 'Full Name', admin.fullName),
                _infoTile(Icons.email_outlined, 'Email', admin.email),
                _infoTile(Icons.badge_outlined, 'Role', roleLabel),
                _infoTile(
                  Icons.circle,
                  'Status',
                  'Online',
                  valueColor: Colors.green,
                ),
                const SizedBox(height: 18),
                SuperAdminSecuritySection(
                  ownEmail: admin.email,
                  // The recovery contact and handover belong to the primary
                  // Super Admin only.
                  showRecoveryContact: isPrimary,
                ),
                const SizedBox(height: 30),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.red,
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(Icons.logout),
                    label: const Text('Sign Out'),
                    onPressed: () async {
                      if (!await confirmSignOut(context)) return;

                      await ref.read(authProvider.notifier).signOut();
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static Widget _infoTile(
    IconData icon,
    String title,
    String value, {
    Color valueColor = AppColors.text1,
  }) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(
          value,
          style: TextStyle(color: valueColor, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}
