import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/extensions/context_extensions.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../viewmodels/auth_viewmodel.dart';

/// Login screen with email → OTP two-step flow.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _emailController = TextEditingController();
  final _otpController = TextEditingController();
  final _emailFocus = FocusNode();
  final _otpFocus = FocusNode();

  @override
  void dispose() {
    _emailController.dispose();
    _otpController.dispose();
    _emailFocus.dispose();
    _otpFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authViewModelProvider);
    final vm = ref.read(authViewModelProvider.notifier);

    // Navigate on successful login.
    ref.listen(authViewModelProvider, (prev, next) {
      if (next.isAuthenticated && !(prev?.isAuthenticated ?? false)) {
        context.go(AppRoutes.home);
      }
      if (next.error != null && next.error != prev?.error) {
        context.showSnack(next.error!, isError: true);
      }
    });

    return Scaffold(
      backgroundColor: AppTheme.surfaceDark,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: AppTheme.spacingL),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppTheme.spacingXxl * 1.5),

              // ── Logo + Title ──
              _buildHeader(context),

              const SizedBox(height: AppTheme.spacingXxl),

              // ── Form ──
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: authState.otpSent
                    ? _buildOtpForm(context, authState, vm)
                    : _buildEmailForm(context, authState, vm),
              ),

              const SizedBox(height: AppTheme.spacingXxl),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      children: [
        // App icon
        Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                gradient: AppTheme.primaryGradient,
                borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.accentViolet.withValues(alpha: 0.3),
                    blurRadius: 24,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.flash_on_rounded,
                color: Colors.white,
                size: 36,
              ),
            )
            .animate()
            .fadeIn(duration: 600.ms)
            .scale(begin: const Offset(0.8, 0.8), curve: Curves.easeOutBack),

        const SizedBox(height: AppTheme.spacingM),

        Text(
          'Ping',
          style: context.textTheme.displayLarge,
        ).animate().fadeIn(delay: 200.ms, duration: 500.ms),

        const SizedBox(height: AppTheme.spacingS),

        Text(
          'Ephemeral conversations.\nNo trace left behind.',
          style: context.textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ).animate().fadeIn(delay: 400.ms, duration: 500.ms),
      ],
    );
  }

  Widget _buildEmailForm(BuildContext context, AuthUiState authState, AuthViewModel vm) {
    return Column(
      key: const ValueKey('email'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Enter your email',
          style: context.textTheme.titleLarge,
        ).animate().fadeIn(duration: 400.ms).slideY(begin: 0.2, end: 0),
        const SizedBox(height: AppTheme.spacingS),
        Text(
              'Enter your email to get started.',
              style: context.textTheme.bodySmall,
            )
            .animate()
            .fadeIn(delay: 100.ms, duration: 400.ms)
            .slideY(begin: 0.2, end: 0),
        const SizedBox(height: AppTheme.spacingL),

        // Email field
        TextField(
              controller: _emailController,
              focusNode: _emailFocus,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              style: context.textTheme.bodyLarge,
              onChanged: vm.setEmail,
              onSubmitted: (_) => _handleSendOtp(vm, authState),
              decoration: InputDecoration(
                hintText: 'you@example.com',
                prefixIcon: const Icon(
                  Icons.email_outlined,
                  color: AppTheme.textMuted,
                  size: 20,
                ),
                suffixIcon: _emailController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        color: AppTheme.textMuted,
                        onPressed: () {
                          _emailController.clear();
                          vm.setEmail('');
                        },
                      )
                    : null,
              ),
            )
            .animate()
            .fadeIn(delay: 200.ms, duration: 400.ms)
            .slideY(begin: 0.1, end: 0),

        const SizedBox(height: AppTheme.spacingL),

        // Send button
        _PrimaryButton(
              label: 'Continue',
              isLoading: authState.isLoading,
              onPressed: () => _handleSendOtp(vm, authState),
            )
            .animate()
            .fadeIn(delay: 300.ms, duration: 400.ms)
            .slideY(begin: 0.1, end: 0),
      ],
    );
  }

  Widget _buildOtpForm(
    BuildContext context,
    AuthUiState authState,
    AuthViewModel vm,
  ) {
    return Column(
      key: const ValueKey('otp'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Back to email
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: authState.isLoading ? null : () => vm.resetOtp(),
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            label: const Text('Change email'),
            style: TextButton.styleFrom(
              foregroundColor: AppTheme.textSecondary,
              padding: EdgeInsets.zero,
            ),
          ),
        ).animate().fadeIn(duration: 400.ms).slideX(begin: -0.1, end: 0),

        const SizedBox(height: AppTheme.spacingM),

        Text('Enter password', style: context.textTheme.titleLarge)
            .animate()
            .fadeIn(delay: 50.ms, duration: 400.ms)
            .slideY(begin: 0.1, end: 0),
        const SizedBox(height: AppTheme.spacingS),
        Text('For ${authState.email}', style: context.textTheme.bodySmall)
            .animate()
            .fadeIn(delay: 100.ms, duration: 400.ms)
            .slideY(begin: 0.1, end: 0),
        const SizedBox(height: AppTheme.spacingL),

        // OTP field
        TextField(
              controller: _otpController,
              focusNode: _otpFocus,
              keyboardType: TextInputType.visiblePassword,
              obscureText: true,
              textAlign: TextAlign.center,
              style: context.textTheme.headlineSmall?.copyWith(
                letterSpacing: 4,
                fontWeight: FontWeight.w700,
              ),
              onSubmitted: (_) => vm.verifyOtp(_otpController.text.trim()),
              decoration: InputDecoration(
                hintText: 'Password',
                hintStyle: context.textTheme.headlineSmall?.copyWith(
                  color: AppTheme.textMuted,
                  letterSpacing: 4,
                ),
              ),
            )
            .animate()
            .fadeIn(delay: 150.ms, duration: 400.ms)
            .slideY(begin: 0.05, end: 0),

        const SizedBox(height: AppTheme.spacingL),

        _PrimaryButton(
              label: 'Sign In',
              isLoading: authState.isLoading,
              onPressed: () => vm.verifyOtp(_otpController.text.trim()),
            )
            .animate()
            .fadeIn(delay: 200.ms, duration: 400.ms)
            .slideY(begin: 0.05, end: 0),
      ],
    );
  }

  void _handleSendOtp(AuthViewModel vm, AuthUiState state) {
    if (!state.isLoading) {
      _emailFocus.unfocus();
      vm.sendOtp();
    }
  }
}

// ── Shared Widgets ──

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({
    required this.label,
    required this.onPressed,
    this.isLoading = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      decoration: BoxDecoration(
        gradient: isLoading ? null : AppTheme.primaryGradient,
        color: isLoading ? AppTheme.surfaceElevated : null,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        boxShadow: isLoading
            ? null
            : [
                BoxShadow(
                  color: AppTheme.accentViolet.withValues(alpha: 0.25),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: ElevatedButton(
        onPressed: isLoading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          ),
        ),
        child: isLoading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  valueColor: AlwaysStoppedAnimation(AppTheme.textPrimary),
                ),
              )
            : Text(label),
      ),
    );
  }
}
