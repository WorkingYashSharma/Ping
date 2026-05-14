import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../repositories/flash_repository.dart';
import '../viewmodels/auth_viewmodel.dart';
import '../core/utils/logger.dart';

enum FlashStatus { idle, searching, matched, chatting, verdict, kept, burned, error }

class FlashState {
  FlashState({
    this.status = FlashStatus.idle,
    this.roomId,
    this.error,
    this.mood,
    this.secondsRemaining = 90,
  });

  final FlashStatus status;
  final String? roomId;
  final String? error;
  final String? mood;
  final int secondsRemaining;

  FlashState copyWith({
    FlashStatus? status,
    String? roomId,
    String? error,
    String? mood,
    int? secondsRemaining,
  }) {
    return FlashState(
      status: status ?? this.status,
      roomId: roomId ?? this.roomId,
      error: error ?? this.error,
      mood: mood ?? this.mood,
      secondsRemaining: secondsRemaining ?? this.secondsRemaining,
    );
  }

  bool get isInVerdictPhase => secondsRemaining <= 10 && secondsRemaining > 0;
}

final flashViewModelProvider =
    StateNotifierProvider<FlashViewModel, FlashState>((ref) {
  final currentUserId = ref.watch(authViewModelProvider).currentUser?.id ?? '';
  return FlashViewModel(
    ref.watch(flashRepositoryProvider),
    currentUserId,
  );
});

class FlashViewModel extends StateNotifier<FlashState> {
  FlashViewModel(this._repo, this._userId) : super(FlashState());

  final FlashRepository _repo;
  final String _userId;
  StreamSubscription? _matchSub;
  Timer? _countdownTimer;

  static const _tag = 'FlashVM';

  String get currentUserId => _userId;

  @override
  void dispose() {
    _matchSub?.cancel();
    _countdownTimer?.cancel();
    super.dispose();
  }

  /// Enter the flash lobby with a selected mood.
  Future<void> enterLobby(String mood) async {
    if (_userId.isEmpty) return;

    state = state.copyWith(status: FlashStatus.searching, mood: mood, error: null);

    try {
      final roomId = await _repo.joinFlashLobby(_userId, mood);

      if (roomId != null) {
        _onMatched(roomId);
      } else {
        // Start watching for match
        _matchSub?.cancel();
        _matchSub = _repo.watchFlashMatch(_userId).listen((matchedRoomId) {
          if (matchedRoomId != null) {
            _onMatched(matchedRoomId);
            _matchSub?.cancel();
            _repo.leaveFlashLobby(_userId);
          }
        });
      }
    } catch (e) {
      Log.e(_tag, 'Failed to enter flash lobby', e);
      state = state.copyWith(status: FlashStatus.error, error: 'Matchmaking failed. Try again.');
    }
  }

  void _onMatched(String roomId) {
    state = state.copyWith(
      status: FlashStatus.matched,
      roomId: roomId,
      secondsRemaining: 90,
    );
    // Small delay before transitioning to chatting
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) {
        state = state.copyWith(status: FlashStatus.chatting);
        _startCountdown();
      }
    });
  }

  /// Start a flash session from a Flare match.
  void startFlareSession(String roomId) {
    state = state.copyWith(
      status: FlashStatus.matched,
      roomId: roomId,
      secondsRemaining: 90,
    );
    // Transition to chatting
    Future.delayed(const Duration(milliseconds: 2000), () {
      if (mounted) {
        state = state.copyWith(status: FlashStatus.chatting);
        _startCountdown();
      }
    });
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final remaining = state.secondsRemaining - 1;

      if (remaining <= 0) {
        timer.cancel();
        // Time's up — auto-burn if no verdict
        submitVerdict(false);
        state = state.copyWith(
          secondsRemaining: 0,
          status: FlashStatus.verdict,
        );
        return;
      }

      if (remaining <= 10 && state.status == FlashStatus.chatting) {
        state = state.copyWith(
          secondsRemaining: remaining,
          status: FlashStatus.verdict,
        );
      } else {
        state = state.copyWith(secondsRemaining: remaining);
      }
    });
  }

  /// Submit the user's verdict.
  Future<void> submitVerdict(bool keep) async {
    if (state.roomId == null) return;

    // Stop the timer immediately to prevent auto-burn during verdict phase
    _countdownTimer?.cancel();

    final verdict = keep ? 'keep' : 'burn';
    try {
      await _repo.submitVerdict(state.roomId!, _userId, verdict);
    } catch (e) {
      Log.e('FlashViewModel', 'Failed to submit verdict: $e');
      // If it fails, the room might be gone. The screen listener will handle navigation.
    }
  }

  /// Mark the session as resolved (after animations finish).
  void markKept() {
    _countdownTimer?.cancel();
    state = FlashState();
  }

  /// Mark the session as burned and trigger cleanup.
  Future<void> markBurned() async {
    _countdownTimer?.cancel();
    if (state.roomId != null) {
      await _repo.burnFlashRoom(state.roomId!);
    }
    state = FlashState();
  }

  /// Leave the lobby (cancel search).
  Future<void> leaveLobby() async {
    _matchSub?.cancel();
    _countdownTimer?.cancel();
    await _repo.leaveFlashLobby(_userId);
    state = FlashState();
  }

  /// Leave an active flash chat session.
  Future<void> leaveChat() async {
    if (state.roomId == null) return;
    _countdownTimer?.cancel();
    final rId = state.roomId!;
    state = FlashState(); // Clear state locally
    await _repo.leaveChat(rId, _userId);
  }

  /// Reset the state completely.
  void reset() {
    _matchSub?.cancel();
    _countdownTimer?.cancel();
    state = FlashState();
  }
}
