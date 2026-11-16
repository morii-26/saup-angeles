import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '/providers/auth_provider.dart';
import '/providers/bootstrap_provider.dart';
import '/providers/session_provider.dart';
import '/utils/app_colors.dart';
import '/utils/input_formatters.dart';
import '/utils/login_identifier.dart';
import '/utils/snackbar_helper.dart';
import '/utils/validators.dart';
import '/widgets/auth/super_admin_recovery_form.dart';
import '/widgets/auth/super_admin_registration_form.dart';
import '/widgets/common/auth_layout.dart';
import '/widgets/common/auth_widgets.dart';
import '/widgets/common/text_field.dart';

class SignInPage extends ConsumerStatefulWidget {
  const SignInPage({super.key});

  @override
  ConsumerState<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends ConsumerState<SignInPage> {
  /// The recovery contact's handover screen instead of the sign-in form.
  bool _showRecovery = false;

  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _emailFocus = FocusNode();
  final _passwordFocus = FocusNode();

  bool _obscurePassword = true;

  /// Shown inline above the button instead of in a snackbar.
  String? _errorMessage;

  /// True from the moment a sign-in starts until it answers. Set synchronously,
  /// so a double click or a held Enter can never start a second attempt, even
  /// before the provider's isLoading flag has rebuilt the button.
  bool _submitting = false;

  // Brake on guessing. Browser-side only (Firebase still throttles on its
  // own, which is the real protection): after [_maxAttempts] failures in a
  // row the form waits [_lockSeconds] before it accepts another try.
  static const _maxAttempts = 5;
  static const _lockSeconds = 30;
  int _failedAttempts = 0;
  DateTime? _lockedUntil;
  Timer? _lockTimer;

  bool get _isLocked =>
      _lockedUntil != null && DateTime.now().isBefore(_lockedUntil!);

  int get _secondsLeft => _lockedUntil == null
      ? 0
      : (_lockedUntil!.difference(DateTime.now()).inMilliseconds / 1000).ceil();

  @override
  void initState() {
    super.initState();

    // This page appears right after the app signs someone out by itself (the
    // account was used on another device, or the session could not be
    // verified). Say why, once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      final notice = ref.read(sessionNoticeProvider);
      if (notice == null) return;

      ref.read(sessionNoticeProvider.notifier).clear();
      SnackbarHelper.showWarning(context, notice);
    });
  }

  @override
  void dispose() {
    _lockTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Runs from the Sign in button AND from pressing Enter in either field.
  Future<void> _handleSignIn() async {
    // Holding Enter fires repeatedly; ignore it while a sign-in is running or
    // while the form is waiting out a lockout.
    if (_submitting || _isLocked || ref.read(authProvider).isLoading) return;

    setState(() => _errorMessage = null);

    if (!_formKey.currentState!.validate()) return;

    // The first box takes an email OR a login code (SADM0001). It is cleaned
    // up for the person (spaces removed, email lower-cased, code in capitals)
    // and shown back in that form. A code is turned into its Firebase Auth
    // address here. The password is NOT touched; it goes exactly as typed.
    final identifier = LoginIdentifier.tryParse(_emailController.text);

    if (identifier == null) return; // the validator already refused it

    _emailController.text = identifier.display;

    final email = identifier.authEmail;

    setState(() => _submitting = true);

    final String? error;

    try {
      error = await ref
          .read(authProvider.notifier)
          .signIn(email: email, password: _passwordController.text);
    } catch (_) {
      // signIn reports its own failures as text; this is the "should never
      // happen" net so the button can never stay stuck on a spinner.
      if (!mounted) return;

      setState(() {
        _submitting = false;
        _errorMessage = 'Something went wrong. Please try again.';
      });

      return;
    }

    // Lets the browser offer to save the password. Done before the mounted
    // check because a successful sign-in swaps this page out.
    if (error == null) TextInput.finishAutofillContext();

    if (!mounted) return;

    setState(() => _submitting = false);

    if (error != null) {
      _registerFailure(error);
      _passwordFocus.requestFocus();
    } else {
      _failedAttempts = 0;
    }
  }

  void _registerFailure(String message) {
    _failedAttempts++;

    if (_failedAttempts < _maxAttempts) {
      setState(() => _errorMessage = message);

      return;
    }

    // Too many in a row: wait, counting down on the button.
    setState(() {
      _errorMessage = 'Too many failed attempts. Please wait '
          '$_lockSeconds seconds, then check your email and password.';
      _lockedUntil = DateTime.now().add(const Duration(seconds: _lockSeconds));
    });

    _lockTimer?.cancel();
    _lockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();

        return;
      }

      if (_isLocked) {
        setState(() {});

        return;
      }

      timer.cancel();

      setState(() {
        _lockedUntil = null;
        _failedAttempts = 0;
        _errorMessage = null;
      });
    });
  }

  /// Enter in the email field: jump to the password field if it's still
  /// empty, otherwise submit straight away.
  void _onEmailSubmitted(String _) {
    if (_passwordController.text.isEmpty) {
      _passwordFocus.requestFocus();
    } else {
      _handleSignIn();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading =
        ref.watch(authProvider.select((s) => s.isLoading)) || _submitting;

    // First run: until a Super Admin exists, ONLY the registration form is
    // shown. Once one exists (or the check could not be made) it is the normal
    // sign-in form.
    final setup = ref.watch(bootstrapStatusProvider);

    return setup.when(
      loading: () => const AuthLayout(
        form: Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (_, _) => AuthLayout(form: _signInOrRecovery(isLoading)),
      data: (status) => status.needsSetup
          ? AuthLayout(
              form: SuperAdminRegistrationForm(
                requiresSetupKey: status.requiresSetupKey,
                onFinished: () => ref.invalidate(bootstrapStatusProvider),
              ),
            )
          : AuthLayout(form: _signInOrRecovery(isLoading)),
    );
  }

  Widget _signInOrRecovery(bool isLoading) {
    return _showRecovery
        ? SuperAdminRecoveryForm(
            onBack: () => setState(() => _showRecovery = false),
          )
        : _buildForm(isLoading);
  }

  // ─── Form ──────────────────────────────────────────────────────────────────

  Widget _buildForm(bool isLoading) {
    return AutofillGroup(
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeading(),
            const SizedBox(height: 28),
            AppTextField(
              controller: _emailController,
              focusNode: _emailFocus,
              autofocus: true,
              label: 'Email or login code',
              hint: 'you@example.com or SADM0001',
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username],
              prefixIcon: const Icon(
                Icons.person_outline_rounded,
                size: 18,
                color: AppColors.text3,
              ),
              autocorrect: false,
              inputFormatters: AppInputFormatters.noSpaces(max: 254),
              validator: Validators.loginIdentifier,
              onChanged: (_) => _clearError(),
              onFieldSubmitted: _onEmailSubmitted,
            ),
            const SizedBox(height: 18),
            AppTextField(
              controller: _passwordController,
              focusNode: _passwordFocus,
              label: 'Password',
              hint: 'Enter your password',
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              prefixIcon: const Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: AppColors.text3,
              ),
              autocorrect: false,
              inputFormatters: [
                LengthLimitingTextInputFormatter(Validators.passwordMaxLength),
              ],
              validator: Validators.loginPassword,
              onChanged: (_) => _clearError(),
              // Pressing Enter in the password field signs in.
              onFieldSubmitted: (_) => _handleSignIn(),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                splashRadius: 18,
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
                icon: Icon(
                  _obscurePassword
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 18,
                  color: AppColors.text3,
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: _errorMessage == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: _ErrorBanner(message: _errorMessage!),
                    ),
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              label: _isLocked ? 'Try again in ${_secondsLeft}s' : 'Sign in',
              isLoading: isLoading,
              // null disables the button while waiting out a lockout.
              onPressed: _isLocked ? null : _handleSignIn,
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () => setState(() => _showRecovery = true),
                child: const Text('Super Admin recovery'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _clearError() {
    if (_errorMessage != null) setState(() => _errorMessage = null);
  }

  // ─── Sub-widgets ───────────────────────────────────────────────────────────

  Widget _buildHeading() {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Welcome back',
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w700,
            color: AppColors.text1,
            letterSpacing: -0.4,
            height: 1.2,
          ),
        ),
        SizedBox(height: 6),
        Text(
          'Sign in with your email or your 8-character login code.',
          style: TextStyle(fontSize: 13.5, color: AppColors.text2),
        ),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;

  const _ErrorBanner({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.priorityHighBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.error.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 16, color: AppColors.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.35,
                color: AppColors.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
