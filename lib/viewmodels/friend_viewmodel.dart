import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/logger.dart';
import '../models/friend_request_model.dart';
import '../models/user_model.dart';
import '../repositories/friend_repository.dart';
import '../services/firebase_service.dart';
import '../viewmodels/auth_viewmodel.dart';

// ── Providers ──

final friendRepositoryProvider = Provider<FriendRepository>((ref) {
  return FriendRepository(ref.watch(firestoreProvider));
});

final friendViewModelProvider =
    StateNotifierProvider<FriendViewModel, FriendState>((ref) {
  final currentUserId =
      ref.watch(authViewModelProvider).currentUser?.id ?? '';
  final currentUser = ref.watch(authViewModelProvider).currentUser;
  return FriendViewModel(
    ref.watch(friendRepositoryProvider),
    currentUserId,
    currentUser,
  );
});

// ── State ──

@immutable
class FriendState {
  const FriendState({
    this.pendingRequests = const [],
    this.friendIds = const [],
    this.friends = const [],
    this.sentRequestIds = const [],
    this.isLoading = false,
    this.error,
  });

  final List<FriendRequestModel> pendingRequests;
  final List<String> friendIds;
  final List<UserModel> friends;
  final List<String> sentRequestIds;
  final bool isLoading;
  final String? error;

  FriendState copyWith({
    List<FriendRequestModel>? pendingRequests,
    List<String>? friendIds,
    List<UserModel>? friends,
    List<String>? sentRequestIds,
    bool? isLoading,
    String? error,
  }) {
    return FriendState(
      pendingRequests: pendingRequests ?? this.pendingRequests,
      friendIds: friendIds ?? this.friendIds,
      friends: friends ?? this.friends,
      sentRequestIds: sentRequestIds ?? this.sentRequestIds,
      isLoading: isLoading ?? this.isLoading,
      error: error,
    );
  }
}

// ── ViewModel ──

class FriendViewModel extends StateNotifier<FriendState> {
  FriendViewModel(this._repo, this._userId, this._user)
      : super(const FriendState()) {
    _init();
  }

  final FriendRepository _repo;
  final String _userId;
  final UserModel? _user;
  
  StreamSubscription? _requestsSub;
  StreamSubscription? _friendsSub;
  StreamSubscription? _sentRequestsSub;

  static const _tag = 'FriendVM';

  void _init() {
    if (_userId.isEmpty) return;

    _requestsSub = _repo.watchPendingRequests(_userId).listen((requests) {
      state = state.copyWith(pendingRequests: requests);
    });

    _friendsSub = _repo.watchFriendIds(_userId).listen((ids) {
      state = state.copyWith(friendIds: ids);
    });

    _sentRequestsSub = _repo.watchSentPendingRequestIds(_userId).listen((ids) {
      state = state.copyWith(sentRequestIds: ids);
    });

    _repo.watchFriends(_userId).listen((users) {
      state = state.copyWith(friends: users);
    });
  }

  @override
  void dispose() {
    _requestsSub?.cancel();
    _friendsSub?.cancel();
    _sentRequestsSub?.cancel();
    super.dispose();
  }

  Future<void> sendRequest(String receiverId) async {
    if (_userId.isEmpty) return;
    try {
      await _repo.sendFriendRequest(
        senderId: _userId,
        receiverId: receiverId,
        senderName: _user?.label,
        senderUsername: _user?.username,
      );
    } catch (e) {
      Log.e(_tag, 'sendRequest failed', e);
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> acceptRequest(FriendRequestModel request) async {
    try {
      await _repo.acceptFriendRequest(request);
    } catch (e) {
      Log.e(_tag, 'acceptRequest failed', e);
    }
  }

  Future<void> rejectRequest(String requestId) async {
    try {
      await _repo.rejectFriendRequest(requestId);
    } catch (e) {
      Log.e(_tag, 'rejectRequest failed', e);
    }
  }

  bool isFriend(String otherUserId) {
    return state.friendIds.contains(otherUserId);
  }
  
  Future<List<UserModel>> fetchFriendsList() async {
    return _repo.getFriends(_userId);
  }
  Future<void> removeFriend(String friendId) async {
    if (_userId.isEmpty) return;
    try {
      await _repo.removeFriend(_userId, friendId);
    } catch (e) {
      Log.e(_tag, 'removeFriend failed', e);
      state = state.copyWith(error: e.toString());
    }
  }
}
