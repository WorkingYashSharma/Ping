import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/anonymous_repository.dart';
import '../viewmodels/auth_viewmodel.dart';
import '../core/utils/logger.dart';

enum LobbyStatus { idle, searching, matched, error }

class AnonymousState {
  AnonymousState({
    this.status = LobbyStatus.idle,
    this.roomId,
    this.error,
  });

  final LobbyStatus status;
  final String? roomId;
  final String? error;

  AnonymousState copyWith({
    LobbyStatus? status,
    String? roomId,
    String? error,
  }) {
    return AnonymousState(
      status: status ?? this.status,
      roomId: roomId ?? this.roomId,
      error: error ?? this.error,
    );
  }
}

final anonymousViewModelProvider =
    StateNotifierProvider<AnonymousViewModel, AnonymousState>((ref) {
  final currentUserId = ref.watch(authViewModelProvider).currentUser?.id ?? '';
  return AnonymousViewModel(
    ref.watch(anonymousRepositoryProvider),
    currentUserId,
  );
});

class AnonymousViewModel extends StateNotifier<AnonymousState> {
  AnonymousViewModel(this._repo, this._userId) : super(AnonymousState());

  final AnonymousRepository _repo;
  final String _userId;
  StreamSubscription? _matchSub;

  static const _tag = 'AnonymousVM';

  @override
  void dispose() {
    _matchSub?.cancel();
    super.dispose();
  }

  Future<void> enterLobby() async {
    if (_userId.isEmpty) return;

    state = state.copyWith(status: LobbyStatus.searching, error: null);

    try {
      final roomId = await _repo.joinLobby(_userId);

      if (roomId != null) {
        state = state.copyWith(status: LobbyStatus.matched, roomId: roomId);
      } else {
        // Start watching for match
        _matchSub?.cancel();
        _matchSub = _repo.watchMatch(_userId).listen((matchedRoomId) {
          if (matchedRoomId != null) {
            state = state.copyWith(
              status: LobbyStatus.matched,
              roomId: matchedRoomId,
            );
            _matchSub?.cancel();
            _repo.leaveLobby(_userId); // Cleanup lobby entry once matched
          }
        });
      }
    } catch (e) {
      Log.e(_tag, 'Failed to enter lobby', e);
      state = state.copyWith(status: LobbyStatus.error, error: 'Matchmaking failed');
    }
  }

  Future<void> leaveLobby() async {
    _matchSub?.cancel();
    await _repo.leaveLobby(_userId);
    state = AnonymousState();
  }
}
