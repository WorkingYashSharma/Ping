import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;

import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../models/user_model.dart';
import '../services/auth_service.dart';

/// Auth repository — orchestrates auth flow and profile data.
class AuthRepository {
  AuthRepository(this._authService, this._firestore);

  final AuthService _authService;
  final FirebaseFirestore _firestore;

  static const _tag = 'AuthRepository';

  /// Whether a valid session exists right now.
  bool get isAuthenticated => _authService.isAuthenticated;

  /// The current user's ID, or null.
  String? get currentUserId => _authService.currentUser?.uid;

  /// Stream of auth state changes.
  Stream<fb.User?> get onAuthStateChange => _authService.onAuthStateChange;

  /// Sign in or register with email + password.
  ///
  /// Returns the user model and whether this is a new user.
  Future<({bool isNewUser, UserModel user})> signInOrRegister({
    required String email,
    required String password,
  }) async {
    final credential = await _authService.signInOrRegister(
      email: email,
      password: password,
    );

    final userId = credential.user!.uid;
    final isNew = credential.additionalUserInfo?.isNewUser ?? false;

    // Create user profile in Firestore if it doesn't exist.
    await _ensureUserProfile(userId, email);

    final profile = await _fetchProfile(userId);
    Log.i(_tag, 'User verified: ${profile.username}, isNew=$isNew');
    return (isNewUser: isNew, user: profile);
  }

  /// Attempt to restore session on app start.
  Future<UserModel?> tryRestoreSession() async {
    try {
      final user = _authService.currentUser;
      if (user == null) {
        Log.i(_tag, 'No existing session');
        return null;
      }

      final profile = await _fetchProfile(user.uid);
      Log.i(_tag, 'Session restored for ${profile.username}');
      return profile;
    } catch (e) {
      Log.w(_tag, 'tryRestoreSession error: $e');
      return null;
    }
  }

  /// Sign out.
  Future<void> signOut() async {
    await _authService.signOut();
  }

  /// Ensure a user profile document exists in Firestore.
  Future<void> _ensureUserProfile(String userId, String email) async {
    final docRef = _firestore
        .collection(AppConstants.collectionUsers)
        .doc(userId);

    final doc = await docRef.get();
    if (!doc.exists) {
      final username = 'user_${userId.substring(0, 8)}';
      await docRef.set({
        'id': userId,
        'username': username,
        'display_name': null,
        'avatar_url': null,
        'email': email,
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      });
      Log.i(_tag, 'Created new user profile: $username');
    }
  }

  /// Fetch user profile from Firestore `users/{uid}`.
  Future<UserModel> _fetchProfile(String userId) async {
    final doc = await _firestore
        .collection(AppConstants.collectionUsers)
        .doc(userId)
        .get();

    if (!doc.exists) {
      throw Exception('User profile not found for $userId');
    }

    final data = doc.data()!;
    data['id'] = doc.id;
    // Handle Firestore Timestamps
    data['created_at'] = _timestampToIso(data['created_at']);
    data['updated_at'] = _timestampToIso(data['updated_at']);
    return UserModel.fromJson(data);
  }

  String _timestampToIso(dynamic value) {
    if (value is Timestamp) {
      return value.toDate().toIso8601String();
    }
    if (value is String) return value;
    return DateTime.now().toIso8601String();
  }
}
