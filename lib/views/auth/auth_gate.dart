import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '/providers/auth_provider.dart';
import '/providers/session_provider.dart';
import '/views/admin/super_admin_shell.dart';
import '/views/home/dashboard.dart';
import 'sign_in_page.dart';

class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key});

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  /// Loads (or clears) the profile for whatever Firebase currently says.
  void _syncProfile(AsyncValue<User?> auth) {
    auth.whenData((firebaseUser) {
      if (firebaseUser == null) {
        ref.read(authProvider.notifier).clearUser();
      } else {
        ref.read(authProvider.notifier).loadCurrentUser();
      }
    });
  }

  @override
  void initState() {
    super.initState();

    // On a page reload the root container (main.dart) has usually already
    // received the restored user before this widget first builds, and
    // ref.listen below only reports LATER changes. Without this one-time
    // check the profile never loads and the loading screen stays forever.
    // After the first frame, because providers can't be changed while the
    // tree is building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _syncProfile(ref.read(authStateChangesProvider));
    });
  }

  @override
  Widget build(BuildContext context) {
    final firebaseAuth = ref.watch(authStateChangesProvider);
    final authState = ref.watch(authProvider);

    // Single-session enforcement: signs this browser out when the account
    // logs in somewhere else. Watched here so it lives as long as the app.
    ref.watch(sessionGuardProvider);

    ref.listen<String?>(sessionNoticeProvider, (previous, next) {
      if (next == null) return;

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(next),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 10),
            showCloseIcon: true,
          ),
        );
    });

    ref.listen<AsyncValue<User?>>(
      authStateChangesProvider,
      (previous, next) => _syncProfile(next),
    );

    return firebaseAuth.when(
      loading: () => const _LoadingScreen(),

      error: (_, __) => const SignInPage(),

      data: (firebaseUser) {
        if (firebaseUser == null) {
          return const SignInPage();
        }

        if (authState.isLoading) {
          return const _LoadingScreen();
        }

        if (authState.user == null && authState.admin == null) {
          // Still waiting for the first profile load.
          if (!authState.isInitialized) return const _LoadingScreen();

          // The load finished without a profile (network or permission
          // error, malformed profile document): offer a way out instead of
          // spinning forever.
          return _LoadFailedScreen(
            onRetry: () => ref.read(authProvider.notifier).loadCurrentUser(),
            onSignOut: () => ref.read(authProvider.notifier).signOut(),
          );
        }

        if (authState.isSuperAdmin) {
          return const SuperAdminShell();
        }

        return const DashboardPage();
      },
    );
  }
}

class _LoadingScreen extends StatelessWidget {
  const _LoadingScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: CircularProgressIndicator(),
      ),
    );
  }
}

class _LoadFailedScreen extends StatelessWidget {
  const _LoadFailedScreen({required this.onRetry, required this.onSignOut});

  final VoidCallback onRetry;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'We could not load your account.',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            const Text('Check your connection and try again.'),
            const SizedBox(height: 20),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(onPressed: onRetry, child: const Text('Retry')),
                const SizedBox(width: 12),
                OutlinedButton(
                  onPressed: onSignOut,
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}