import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/utils/logger.dart';
import '../models/user_model.dart';
import '../repositories/user_repository.dart';
import '../repositories/storage_repository.dart';
import 'auth_viewmodel.dart';

final profileViewModelProvider =
    StateNotifierProvider<ProfileViewModel, ProfileState>((ref) {
  return ProfileViewModel(
    ref.watch(userRepositoryProvider),
    ref.watch(storageRepositoryProvider),
    ref,
  );
});

class ProfileState {
  ProfileState({
    this.isLoading = false,
    this.isCheckingUsername = false,
    this.isUsernameAvailable,
    this.error,
    this.successMessage,
  });

  final bool isLoading;
  final bool isCheckingUsername;
  final bool? isUsernameAvailable;
  final String? error;
  final String? successMessage;

  ProfileState copyWith({
    bool? isLoading,
    bool? isCheckingUsername,
    bool? isUsernameAvailable,
    String? error,
    String? successMessage,
    bool clearError = false,
    bool clearSuccess = false,
  }) {
    return ProfileState(
      isLoading: isLoading ?? this.isLoading,
      isCheckingUsername: isCheckingUsername ?? this.isCheckingUsername,
      isUsernameAvailable: isUsernameAvailable ?? this.isUsernameAvailable,
      error: clearError ? null : (error ?? this.error),
      successMessage: clearSuccess ? null : (successMessage ?? this.successMessage),
    );
  }
}

class ProfileViewModel extends StateNotifier<ProfileState> {
  ProfileViewModel(this._userRepo, this._storageRepo, this._ref)
      : super(ProfileState());

  final UserRepository _userRepo;
  final StorageRepository _storageRepo;
  final Ref _ref;

  static const _tag = 'ProfileVM';

  Future<void> checkUsername(String username) async {
    if (username.length < 3) {
      state = state.copyWith(isUsernameAvailable: null);
      return;
    }

    state = state.copyWith(isCheckingUsername: true, clearError: true);
    try {
      final currentUsername = _ref.read(authViewModelProvider).currentUser?.username;
      if (username.toLowerCase() == currentUsername?.toLowerCase()) {
        state = state.copyWith(isCheckingUsername: false, isUsernameAvailable: true);
        return;
      }

      final available = await _userRepo.isUsernameAvailable(username);
      state = state.copyWith(isCheckingUsername: false, isUsernameAvailable: available);
    } catch (e) {
      state = state.copyWith(isCheckingUsername: false, error: e.toString());
    }
  }

  Future<void> updateProfile({
    required String displayName,
    required String username,
    required int age,
    required String gender,
  }) async {
    state = state.copyWith(isLoading: true, clearError: true, clearSuccess: false);
    try {
      final user = _ref.read(authViewModelProvider).currentUser;
      if (user == null) throw Exception('Not authenticated');

      // 1. Update username if changed
      if (username.toLowerCase() != user.username.toLowerCase()) {
        await _userRepo.updateUsername(userId: user.id, username: username);
      }

      // 2. Update other fields
      final updatedUser = await _userRepo.updateProfile(
        userId: user.id,
        displayName: displayName,
        age: age,
        gender: gender,
      );

      // 3. Update AuthViewModel state
      _ref.read(authViewModelProvider.notifier).updateCurrentUser(updatedUser);

      state = state.copyWith(
        isLoading: false,
        successMessage: 'Profile updated successfully!',
      );
    } catch (e) {
      Log.e(_tag, 'updateProfile failed', e);
      state = state.copyWith(isLoading: false, error: e.toString());
    }
  }
}
