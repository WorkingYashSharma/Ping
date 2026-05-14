import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/constants/app_constants.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';
import '../models/user_model.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/firebase_service.dart';

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository(ref.watch(firestoreProvider));
});

/// Repository for user profile operations.
///
/// Handles:
/// - Username search (with prefix matching for live search)
/// - Username uniqueness check
/// - Profile updates (username, display name, avatar)
class UserRepository {
  UserRepository(this._firestore);

  final FirebaseFirestore _firestore;

  static const _tag = 'UserRepository';

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection(AppConstants.collectionUsers);

  /// Search users by username prefix.
  ///
  /// - Excludes the current user (no self-chat).
  /// - Uses Firestore range query for prefix matching.
  /// - Limited to 20 results for performance.
  Future<List<UserModel>> searchUsers({
    required String query,
    required String currentUserId,
  }) async {
    if (query.length < AppConstants.searchMinChars) return [];

    try {
      final lowerQuery = query.toLowerCase();
      final snapshot = await _usersRef
          .where('username', isGreaterThanOrEqualTo: lowerQuery)
          .where('username', isLessThan: '${lowerQuery}z')
          .limit(20)
          .get();

      return snapshot.docs
          .map((doc) {
            final data = doc.data();
            data['id'] = doc.id;
            data['created_at'] = _timestampToIso(data['created_at']);
            data['updated_at'] = _timestampToIso(data['updated_at']);
            return UserModel.fromJson(data);
          })
          .where((u) => u.id != currentUserId)
          .toList();
    } catch (e, stack) {
      Log.e(_tag, 'searchUsers failed', e, stack);
      throw ApiException('Search failed. Please try again.', e);
    }
  }

  /// Check if a username is available (case-insensitive).
  Future<bool> isUsernameAvailable(String username) async {
    try {
      final snapshot = await _usersRef
          .where('username', isEqualTo: username.toLowerCase())
          .limit(1)
          .get();

      return snapshot.docs.isEmpty;
    } catch (e, stack) {
      Log.e(_tag, 'isUsernameAvailable failed', e, stack);
      throw ApiException('Could not check username availability.', e);
    }
  }

  /// Update the current user's username.
  Future<UserModel> updateUsername({
    required String userId,
    required String username,
  }) async {
    if (!_isValidUsername(username)) {
      throw const ApiException(
        'Username must be 3-20 characters, letters, numbers, and underscores only.',
      );
    }

    final available = await isUsernameAvailable(username);
    if (!available) {
      throw const DuplicateException('This username is already taken.');
    }

    try {
      await _usersRef.doc(userId).update({
        'username': username.toLowerCase(),
        'updated_at': FieldValue.serverTimestamp(),
      });

      Log.i(_tag, 'Username updated to $username');
      return await getUserById(userId);
    } catch (e, stack) {
      Log.e(_tag, 'updateUsername failed', e, stack);
      throw ApiException('Failed to update username.', e);
    }
  }

  /// Update display name and/or avatar.
  Future<UserModel> updateProfile({
    required String userId,
    String? displayName,
    String? avatarUrl,
    int? age,
    String? gender,
  }) async {
    try {
      final updates = <String, dynamic>{
        'updated_at': FieldValue.serverTimestamp(),
      };
      if (displayName != null) updates['display_name'] = displayName;
      if (avatarUrl != null) updates['avatar_url'] = avatarUrl;
      if (age != null) updates['age'] = age;
      if (gender != null) updates['gender'] = gender;

      await _usersRef.doc(userId).update(updates);
      return await getUserById(userId);
    } catch (e, stack) {
      Log.e(_tag, 'updateProfile failed', e, stack);
      if (e is AppException) rethrow;
      throw ApiException('Failed to update profile.', e);
    }
  }

  /// Fetch a single user by ID.
  Future<UserModel> getUserById(String userId) async {
    try {
      final doc = await _usersRef.doc(userId).get();
      if (!doc.exists) {
        throw NotFoundException('User not found.', null);
      }

      final data = doc.data()!;
      data['id'] = doc.id;
      data['created_at'] = _timestampToIso(data['created_at']);
      data['updated_at'] = _timestampToIso(data['updated_at']);
      return UserModel.fromJson(data);
    } catch (e, stack) {
      Log.e(_tag, 'getUserById failed', e, stack);
      if (e is AppException) rethrow;
      throw NotFoundException('User not found.', e);
    }
  }

  bool _isValidUsername(String username) {
    return RegExp(r'^[a-zA-Z0-9_]{3,20}$').hasMatch(username);
  }

  String _timestampToIso(dynamic value) {
    if (value is Timestamp) {
      return value.toDate().toIso8601String();
    }
    if (value is String) return value;
    return DateTime.now().toIso8601String();
  }
}
