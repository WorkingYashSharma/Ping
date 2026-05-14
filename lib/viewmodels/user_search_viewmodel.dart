import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';
import '../models/user_model.dart';
import '../repositories/user_repository.dart';
import '../services/firebase_service.dart';
import '../viewmodels/auth_viewmodel.dart';

// ── Providers ──

final userRepositoryProvider = Provider<UserRepository>((ref) {
  return UserRepository(ref.watch(firestoreProvider));
});

final userSearchViewModelProvider =
    StateNotifierProvider<UserSearchViewModel, UserSearchState>((ref) {
  final currentUserId =
      ref.watch(authViewModelProvider).currentUser?.id ?? '';
  return UserSearchViewModel(
    ref.watch(userRepositoryProvider),
    currentUserId,
  );
});

// ── State ──

@immutable
class UserSearchState {
  const UserSearchState({
    this.query = '',
    this.results = const [],
    this.isLoading = false,
    this.error,
    this.hasSearched = false,
  });

  final String query;
  final List<UserModel> results;
  final bool isLoading;
  final String? error;

  /// True after at least one search has been executed.
  final bool hasSearched;

  bool get isEmpty => hasSearched && results.isEmpty && !isLoading;

  UserSearchState copyWith({
    String? query,
    List<UserModel>? results,
    bool? isLoading,
    String? error,
    bool? hasSearched,
    bool clearError = false,
  }) {
    return UserSearchState(
      query: query ?? this.query,
      results: results ?? this.results,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      hasSearched: hasSearched ?? this.hasSearched,
    );
  }
}

// ── ViewModel ──

class UserSearchViewModel extends StateNotifier<UserSearchState> {
  UserSearchViewModel(this._repo, this._currentUserId)
      : super(const UserSearchState());

  final UserRepository _repo;
  final String _currentUserId;

  static const _tag = 'UserSearchVM';

  Timer? _debounce;

  void onQueryChanged(String query) {
    final trimmed = query.trim();
    _debounce?.cancel();

    if (trimmed.length < AppConstants.searchMinChars) {
      state = state.copyWith(
        query: trimmed,
        results: [],
        hasSearched: false,
        clearError: true,
      );
      return;
    }

    state = state.copyWith(query: trimmed, isLoading: true, clearError: true);

    _debounce = Timer(AppConstants.searchDebounce, () {
      _executeSearch(trimmed);
    });
  }

  Future<void> search() async {
    final query = state.query.trim();
    if (query.length < AppConstants.searchMinChars) return;
    await _executeSearch(query);
  }

  void clear() {
    _debounce?.cancel();
    state = const UserSearchState();
  }

  Future<void> _executeSearch(String query) async {
    try {
      final results = await _repo.searchUsers(
        query: query,
        currentUserId: _currentUserId,
      );

      if (state.query == query) {
        state = state.copyWith(
          results: results,
          isLoading: false,
          hasSearched: true,
        );
      }
    } on AppException catch (e) {
      if (state.query == query) {
        state = state.copyWith(isLoading: false, error: e.message);
      }
    } catch (e) {
      Log.e(_tag, 'Search failed', e);
      if (state.query == query) {
        state = state.copyWith(
          isLoading: false,
          error: 'Search failed. Please try again.',
        );
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}
