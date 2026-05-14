import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/logger.dart';
import '../models/flare_model.dart';
import '../repositories/flare_repository.dart';
import '../viewmodels/auth_viewmodel.dart';

// ── State ──

enum FlareUiStatus {
  /// No flare activity.
  idle,

  /// User is composing a flare message.
  composing,

  /// User has fired a flare and is waiting for someone to catch it.
  broadcasting,

  /// Someone caught the user's flare — transitioning to Flash Chat.
  caught,

  /// The flare expired with no takers.
  expired,

  /// An error occurred.
  error,
}

class FlareState {
  const FlareState({
    this.status = FlareUiStatus.idle,
    this.myFlare,
    this.incomingFlare,
    this.secondsRemaining = 60,
    this.canFire = true,
    this.cooldownRemaining = 0,
    this.matchedRoomId,
    this.error,
  });

  final FlareUiStatus status;
  final FlareModel? myFlare;
  final FlareModel? incomingFlare;
  final int secondsRemaining;
  final bool canFire;
  final int cooldownRemaining; // seconds
  final String? matchedRoomId;
  final String? error;

  FlareState copyWith({
    FlareUiStatus? status,
    FlareModel? myFlare,
    FlareModel? incomingFlare,
    int? secondsRemaining,
    bool? canFire,
    int? cooldownRemaining,
    String? matchedRoomId,
    String? error,
    bool clearMyFlare = false,
    bool clearIncoming = false,
    bool clearError = false,
    bool clearRoom = false,
  }) {
    return FlareState(
      status: status ?? this.status,
      myFlare: clearMyFlare ? null : (myFlare ?? this.myFlare),
      incomingFlare:
          clearIncoming ? null : (incomingFlare ?? this.incomingFlare),
      secondsRemaining: secondsRemaining ?? this.secondsRemaining,
      canFire: canFire ?? this.canFire,
      cooldownRemaining: cooldownRemaining ?? this.cooldownRemaining,
      matchedRoomId: clearRoom ? null : (matchedRoomId ?? this.matchedRoomId),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

// ── Provider ──

final flareViewModelProvider =
    StateNotifierProvider<FlareViewModel, FlareState>((ref) {
  final userId = ref.watch(authViewModelProvider).currentUser?.id ?? '';
  return FlareViewModel(
    ref.watch(flareRepositoryProvider),
    userId,
  );
});

// ── ViewModel ──

class FlareViewModel extends StateNotifier<FlareState> {
  FlareViewModel(this._repo, this._userId) : super(const FlareState()) {
    if (_userId.isNotEmpty) {
      _checkCooldown();
      startWatchingFlares();
    }
  }

  final FlareRepository _repo;
  final String _userId;

  StreamSubscription? _flareSub;
  StreamSubscription? _myFlareSub;
  Timer? _countdownTimer;
  Timer? _cooldownTimer;

  static const _tag = 'FlareVM';

  String get currentUserId => _userId;

  @override
  void dispose() {
    _flareSub?.cancel();
    _myFlareSub?.cancel();
    _countdownTimer?.cancel();
    _cooldownTimer?.cancel();
    super.dispose();
  }

  // ── Public API ──

  /// Open the compose overlay.
  void startComposing() {
    state = state.copyWith(status: FlareUiStatus.composing, clearError: true);
  }

  /// Cancel composing.
  void cancelComposing() {
    state = state.copyWith(status: FlareUiStatus.idle);
  }

  /// Fire a Flare to all active users.
  Future<void> fireFlare(String message, String color) async {
    if (_userId.isEmpty) return;

    // Validate word count
    final wordCount = message.trim().split(RegExp(r'\s+')).length;
    if (wordCount == 0 || wordCount > 10) {
      state = state.copyWith(
        error: 'Your flare must be 1-10 words.',
        status: FlareUiStatus.error,
      );
      return;
    }

    // Check cooldown
    final canFire = await _repo.checkCooldown(_userId);
    if (!canFire) {
      final remaining = await _repo.getCooldownRemaining(_userId);
      state = state.copyWith(
        canFire: false,
        cooldownRemaining: remaining,
        error: 'Cooldown active. Try again later.',
        status: FlareUiStatus.error,
      );
      return;
    }

    state = state.copyWith(
      status: FlareUiStatus.broadcasting,
      secondsRemaining: 60,
      clearError: true,
    );

    final flareId = await _repo.fireFlare(
      userId: _userId,
      message: message.trim(),
      color: color,
    );

    if (flareId == null) {
      state = state.copyWith(
        status: FlareUiStatus.error,
        error: 'Failed to fire flare. Try again.',
      );
      return;
    }

    // Start watching our own flare for catch events
    _watchMyFlare(flareId);

    // Start 60s countdown
    _startBroadcastCountdown(flareId);

    // Update cooldown state
    state = state.copyWith(canFire: true, cooldownRemaining: 0);
    _startCooldownTimer();

    Log.i(_tag, '🚀 Flare fired: $flareId');
  }

  /// Attempt to catch an incoming flare.
  Future<bool> catchFlare(String flareId) async {
    if (_userId.isEmpty) return false;

    final roomId = await _repo.catchFlare(
      flareId: flareId,
      catcherId: _userId,
    );

    if (roomId != null) {
      state = state.copyWith(
        matchedRoomId: roomId,
        clearIncoming: true,
      );
      Log.i(_tag, '⚡ Caught flare $flareId! Room: $roomId');
      return true;
    } else {
      // Too slow or error
      state = state.copyWith(clearIncoming: true);
      Log.w(_tag, 'Failed to catch flare $flareId — too slow!');
      return false;
    }
  }

  /// Dismiss an incoming flare banner.
  void dismissIncoming() {
    state = state.copyWith(clearIncoming: true);
  }

  /// Cancel an active broadcast.
  Future<void> cancelBroadcast() async {
    _countdownTimer?.cancel();
    _myFlareSub?.cancel();

    if (state.myFlare != null) {
      await _repo.expireFlare(state.myFlare!.id);
    }

    state = state.copyWith(
      status: FlareUiStatus.idle,
      clearMyFlare: true,
    );
  }

  /// Reset after a catch/expire transition.
  void reset() {
    _countdownTimer?.cancel();
    _myFlareSub?.cancel();
    state = state.copyWith(
      status: FlareUiStatus.idle,
      clearMyFlare: true,
      clearIncoming: true,
      clearRoom: true,
      clearError: true,
    );
  }

  /// Clear the matched room after navigation.
  void clearMatchedRoom() {
    state = state.copyWith(clearRoom: true);
  }

  // ── Watching ──

  /// Start watching for incoming flares from other users.
  void startWatchingFlares() {
    _flareSub?.cancel();
    _flareSub = _repo.watchActiveFlare().listen((flare) {
      if (!mounted) return;

      if (flare == null) {
        // No active flare or it expired
        if (state.incomingFlare != null) {
          state = state.copyWith(clearIncoming: true);
        }
        return;
      }

      // Don't show our own flare
      if (flare.senderId == _userId) return;

      // Don't show if we're already broadcasting
      if (state.status == FlareUiStatus.broadcasting) return;

      state = state.copyWith(incomingFlare: flare);
      Log.d(_tag, '📡 Incoming flare from ${flare.senderId}: "${flare.message}"');
    }, onError: (e) {
      Log.e(_tag, 'Watch flares error', e);
    });
  }

  // ── Private ──

  void _watchMyFlare(String flareId) {
    _myFlareSub?.cancel();
    _myFlareSub = _repo.watchFlare(flareId).listen((flare) {
      if (!mounted) return;

      if (flare == null) {
        // Flare was removed
        return;
      }

      state = state.copyWith(myFlare: flare);

      if (flare.status == FlareStatus.caught && flare.roomId != null) {
        // Someone caught our flare!
        _countdownTimer?.cancel();
        state = state.copyWith(
          status: FlareUiStatus.caught,
          matchedRoomId: flare.roomId,
        );
        Log.i(_tag, '⚡ Our flare was caught! Room: ${flare.roomId}');

        // Clean up the flare after a short delay
        Future.delayed(const Duration(seconds: 3), () {
          _repo.removeFlare(flareId);
        });
      }
    }, onError: (e) {
      Log.e(_tag, 'Watch my flare error', e);
    });
  }

  void _startBroadcastCountdown(String flareId) {
    _countdownTimer?.cancel();
    state = state.copyWith(secondsRemaining: 60);

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final remaining = state.secondsRemaining - 1;

      if (remaining <= 0) {
        timer.cancel();
        _myFlareSub?.cancel();
        _repo.expireFlare(flareId);

        state = state.copyWith(
          status: FlareUiStatus.expired,
          secondsRemaining: 0,
        );

        Log.i(_tag, '⏰ Flare $flareId expired — no one caught it.');

        // Clean up
        Future.delayed(const Duration(seconds: 3), () {
          _repo.removeFlare(flareId);
        });
        return;
      }

      state = state.copyWith(secondsRemaining: remaining);
    });
  }

  Future<void> _checkCooldown() async {
    final canFire = await _repo.checkCooldown(_userId);
    final remaining = await _repo.getCooldownRemaining(_userId);
    state = state.copyWith(
      canFire: canFire,
      cooldownRemaining: remaining,
    );

    if (!canFire) {
      _startCooldownTimer();
    }
  }

  void _startCooldownTimer() {
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      final remaining = state.cooldownRemaining - 1;
      if (remaining <= 0) {
        timer.cancel();
        state = state.copyWith(canFire: true, cooldownRemaining: 0);
      } else {
        state = state.copyWith(cooldownRemaining: remaining);
      }
    });
  }
}
