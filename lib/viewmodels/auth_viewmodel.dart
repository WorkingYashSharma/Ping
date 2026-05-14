import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';
import '../models/user_model.dart';
import '../repositories/auth_repository.dart';
import '../services/auth_service.dart';
import '../services/firebase_service.dart';

// ── Providers ──

final authServiceProvider = Provider<AuthService>((ref) {
  return AuthService(ref.watch(firebaseAuthProvider));
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(
    ref.watch(authServiceProvider),
    ref.watch(firestoreProvider),
  );
});

final authViewModelProvider =
    StateNotifierProvider<AuthViewModel, AuthUiState>((ref) {
  return AuthViewModel(ref.watch(authRepositoryProvider));
});

/// Watches auth state changes for routing decisions.
final authStateChangesProvider = StreamProvider<fb.User?>((ref) {
  return ref.watch(authRepositoryProvider).onAuthStateChange;
});

// ── State ──

@immutable
class AuthUiState {
  const AuthUiState({
    this.currentUser,
    this.email = '',
    this.isLoading = false,
    this.error,
    this.otpSent = false,
    this.isNewUser = false,
  });

  final UserModel? currentUser;
  final String email;
  final bool isLoading;
  final String? error;

  /// In the new flow, this means "email submitted, show password field".
  final bool otpSent;
  final bool isNewUser;

  bool get isAuthenticated => currentUser != null;

  AuthUiState copyWith({
    UserModel? currentUser,
    String? email,
    bool? isLoading,
    String? error,
    bool? otpSent,
    bool? isNewUser,
    bool clearError = false,
    bool clearUser = false,
  }) {
    return AuthUiState(
      currentUser: clearUser ? null : (currentUser ?? this.currentUser),
      email: email ?? this.email,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      otpSent: otpSent ?? this.otpSent,
      isNewUser: isNewUser ?? this.isNewUser,
    );
  }
}

// ── ViewModel ──

class AuthViewModel extends StateNotifier<AuthUiState> {
  AuthViewModel(this._repo) : super(const AuthUiState());

  final AuthRepository _repo;

  static const _tag = 'AuthViewModel';

  /// Try to restore an existing session on app start.
  Future<void> tryAutoLogin() async {
    state = state.copyWith(isLoading: true, clearError: true);

    final user = await _repo.tryRestoreSession();
    if (user != null) {
      state = state.copyWith(currentUser: user, isLoading: false);
    } else {
      state = state.copyWith(isLoading: false);
    }
  }

  /// Update the email field.
  void setEmail(String email) {
    state = state.copyWith(email: email, clearError: true);
  }

  /// Submit email — moves to password step.
  Future<void> sendOtp() async {
    final email = state.email.trim();
    if (email.isEmpty || !_isValidEmail(email)) {
      state = state.copyWith(error: 'Please enter a valid email address.');
      return;
    }

    // No network call needed — just advance to password step.
    state = state.copyWith(otpSent: true, clearError: true);
    Log.i(_tag, 'Email submitted: $email');
  }

  /// Sign in with password (replaces verifyOtp).
  Future<void> verifyOtp(String password) async {
    if (password.length < 6) {
      state = state.copyWith(error: 'Password must be at least 6 characters.');
      return;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final result = await _repo.signInOrRegister(
        email: state.email.trim(),
        password: password,
      );
      state = state.copyWith(
        isLoading: false,
        currentUser: result.user,
        isNewUser: result.isNewUser,
      );
      Log.i(_tag, 'Login complete, isNew=${result.isNewUser}');
    } on AppException catch (e) {
      state = state.copyWith(isLoading: false, error: e.message);
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        error: 'Authentication failed. Please try again.',
      );
    }
  }

  /// Go back from password entry to email entry.
  void resetOtp() {
    state = state.copyWith(otpSent: false, clearError: true);
  }

  /// Sign out.
  Future<void> signOut() async {
    await _repo.signOut();
    state = const AuthUiState();
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[\w\.\-\+]+@[\w\.\-]+\.\w{2,}$').hasMatch(email);
  }

  void updateCurrentUser(UserModel user) {
    state = state.copyWith(currentUser: user);
  }
}
