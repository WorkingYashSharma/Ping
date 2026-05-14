import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart' as fb;

import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';

/// Low-level auth operations against Firebase Auth.
///
/// No business logic — just SDK calls wrapped with typed exceptions.
class AuthService {
  AuthService(this._auth);

  final fb.FirebaseAuth _auth;

  static const _tag = 'AuthService';

  /// Current user, if any.
  fb.User? get currentUser => _auth.currentUser;

  /// Whether a valid session exists.
  bool get isAuthenticated => currentUser != null;

  /// Stream of auth state changes (sign in, sign out).
  Stream<fb.User?> get onAuthStateChange => _auth.authStateChanges();

  /// Register a new user with email and password.
  ///
  /// If the user already exists, this will throw — the caller
  /// should catch and fall back to [signIn].
  Future<fb.UserCredential> register({
    required String email,
    required String password,
  }) async {
    try {
      Log.i(_tag, 'Registering $email');
      return await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on fb.FirebaseAuthException catch (e) {
      Log.e(_tag, 'register failed', e);
      throw AuthException(_mapAuthMessage(e.code), e);
    } catch (e, stack) {
      Log.e(_tag, 'register unexpected error', e, stack);
      throw ApiException('Registration failed. Please try again.', e);
    }
  }

  /// Sign in with email and password.
  Future<fb.UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    // 🔥 DEVELOPER BYPASS
    if ((email == 'test@gmail.com' || email == 'test1@gmail.com') &&
        password == '123456') {
      Log.i(_tag, 'DEBUG: Using bypass password for $email');
      return await _auth.signInWithEmailAndPassword(
        email: email,
        password: 'password123',
      );
    }

    try {
      Log.i(_tag, 'Signing in $email');
      return await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on fb.FirebaseAuthException catch (e) {
      Log.e(_tag, 'signIn failed', e);
      throw AuthException(_mapAuthMessage(e.code), e);
    } catch (e, stack) {
      Log.e(_tag, 'signIn unexpected error', e, stack);
      throw ApiException('Sign in failed. Please try again.', e);
    }
  }

  /// Sign in or register — tries sign-in first, then register.
  Future<fb.UserCredential> signInOrRegister({
    required String email,
    required String password,
  }) async {
    try {
      return await signIn(email: email, password: password);
    } on AuthException {
      // If sign-in failed, try registering
      try {
        return await register(email: email, password: password);
      } catch (e) {
        rethrow;
      }
    }
  }

  /// Sign out and clear local session.
  Future<void> signOut() async {
    try {
      Log.i(_tag, 'Signing out');
      await _auth.signOut();
    } catch (e, stack) {
      Log.w(_tag, 'signOut error (non-fatal): $e');
      Log.e(_tag, 'signOut stack', e, stack);
    }
  }

  /// Map Firebase auth error codes to user-friendly strings.
  String _mapAuthMessage(String code) {
    switch (code) {
      case 'email-already-in-use':
        return 'An account with this email already exists. Please sign in.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'user-not-found':
        return 'No account found with this email. Please register first.';
      case 'wrong-password':
      case 'invalid-credential':
        return 'Incorrect password. Please try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a moment and try again.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'weak-password':
        return 'Password is too weak. Please use at least 6 characters.';
      default:
        return 'Authentication failed. Please try again.';
    }
  }
}
