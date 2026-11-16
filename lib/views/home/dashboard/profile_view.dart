import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/utils/app_colors.dart';
import '/providers/auth_provider.dart';
import '/widgets/common/user_avatar.dart';
import '/widgets/common/dialog_kit.dart';
import '/widgets/common/dispatcher_change_password_dialog.dart';
import '/utils/glass_dashboard_theme.dart';

class ProfileView extends ConsumerWidget {
  const ProfileView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authProvider);
    final user = authState.user;

    if (authState.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (user == null) {
      return const Center(child: Text("User data not found."));
    }

    return Container(
      // Top-aligned: the card starts under the header and scrolls with the
      // page, instead of floating in the middle of a tall window.
      child: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topCenter,
          child: Container(
            width: 550,
            margin: const EdgeInsets.all(30),
            padding: const EdgeInsets.all(30),
            decoration: panelDecoration(context, radius: 15),
            child: Column(
              children: [
                UserAvatar(photoUrl: user.photoURL, radius: 55),

                const SizedBox(height: 20),

                Text(
                  user.fullName,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 5),

                Text(user.role, style: const TextStyle(color: AppColors.text2)),

                const SizedBox(height: 35),

                _infoTile(Icons.person_outline, "Full Name", user.fullName),

                _infoTile(Icons.email_outlined, "Email", user.email),

                _infoTile(Icons.badge_outlined, "Role", user.role),

                _infoTile(
                  Icons.circle,
                  "Status",
                  "Online",
                  valueColor: Colors.green,
                ),

                _infoTile(
                  Icons.confirmation_number_outlined,
                  "Employee ID",
                  user.employeeId,
                ),

                const SizedBox(height: 30),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.lock_reset_rounded),
                    label: const Text("Change Password"),
                    onPressed: () => showDispatcherChangePasswordDialog(context),
                  ),
                ),

                const SizedBox(height: 12),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.logout),
                    label: const Text("Sign Out"),
                    onPressed: () async {
                      final shouldSignOut = await showConfirmDialog(
                        context,
                        title: 'Sign out of your account?',
                        message: 'You will need to sign in again to continue '
                            'using the dashboard.',
                        confirmLabel: 'Yes, Sign Out',
                        cancelLabel: 'No, Stay Signed In',
                        tone: DialogTone.danger,
                        icon: Icons.logout_rounded,
                        barrierDismissible: false,
                      );
                      if (!shouldSignOut) return;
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