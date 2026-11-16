import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/auth_provider.dart';
import '/utils/app_colors.dart';
import '/widgets/admin/change_password_form.dart';
import '/widgets/common/auth_layout.dart';

/// Shown instead of the dashboard until a new Super Admin replaces the
/// password that was emailed to them. firestore.rules keep the data closed
/// meanwhile, so this is not just a screen that could be skipped.
class ForcePasswordChangePage extends ConsumerWidget {
  const ForcePasswordChangePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AuthLayout(
      form: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Choose your own password',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: AppColors.text1,
              letterSpacing: -0.4,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'The password in your email was only for the first sign-in, and '
            'it may sit in more than one inbox. Replace it now. Use at least '
            '12 characters with an uppercase letter, a lowercase letter and '
            'a number. You will sign in again afterwards.',
            softWrap: true,
            style: TextStyle(fontSize: 13.5, height: 1.45, color: AppColors.text2),
          ),
          const SizedBox(height: 24),
          const ChangePasswordForm(),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: () => ref.read(authProvider.notifier).signOut(),
              child: const Text('Sign out'),
            ),
          ),
        ],
      ),
    );
  }
}
