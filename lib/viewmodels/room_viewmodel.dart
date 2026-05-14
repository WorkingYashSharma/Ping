import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';
import '../models/room_model.dart';
import '../repositories/room_repository.dart';
import '../services/ephemeral_service.dart';
import '../viewmodels/auth_viewmodel.dart';

// ── Providers ──

// Providers moved to RoomRepository.dart and EphemeralService.dart

final roomViewModelProvider =
    StateNotifierProvider<RoomViewModel, RoomState>((ref) {
  final currentUserId =
      ref.watch(authViewModelProvider).currentUser?.id ?? '';
  return RoomViewModel(
    ref.watch(roomRepositoryProvider),
    ref.watch(ephemeralServiceProvider),
    currentUserId,
  );
});

// ── State ──

@immutable
class RoomState {
  const RoomState({
    this.rooms = const [],
    this.isLoading = false,
    this.error,
    this.creatingRoomForUserId,
  });

  final List<RoomModel> rooms;
  final bool isLoading;
  final String? error;

  /// When non-null, we're creating/fetching a room with this user.
  final String? creatingRoomForUserId;

  bool get isCreatingRoom => creatingRoomForUserId != null;

  RoomState copyWith({
    List<RoomModel>? rooms,
    bool? isLoading,
    String? error,
    String? creatingRoomForUserId,
    bool clearError = false,
    bool clearCreating = false,
  }) {
    return RoomState(
      rooms: rooms ?? this.rooms,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      creatingRoomForUserId: clearCreating
          ? null
          : (creatingRoomForUserId ?? this.creatingRoomForUserId),
    );
  }
}

// ── ViewModel ──

class RoomViewModel extends StateNotifier<RoomState> {
  RoomViewModel(this._repo, this._ephemeralService, this._currentUserId) : super(const RoomState()) {
    _init();
  }

  final RoomRepository _repo;
  final EphemeralService _ephemeralService;
  final String _currentUserId;
  StreamSubscription? _subscription;

  static const _tag = 'RoomViewModel';

  void _init() {
    if (_currentUserId.isEmpty) return;
    
    state = state.copyWith(isLoading: true);
    
    _subscription = _repo.watchRoomsForUser(_currentUserId).listen(
      (rooms) {
        if (mounted) {
          state = state.copyWith(rooms: rooms, isLoading: false);
        }
      },
      onError: (e) {
        Log.e(_tag, 'Rooms stream error', e);
        if (mounted) {
          state = state.copyWith(isLoading: false, error: 'Connection error.');
        }
      },
    );

    // Track ALL room IDs for the 60s burn timer (including flash/empty ones).
    _repo.watchAllRoomIdsForUser(_currentUserId).listen((ids) {
      _ephemeralService.watchRooms(ids);
    });
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  /// Manually refresh rooms (still kept for RefreshIndicator).
  Future<void> loadRooms() async {
    if (_currentUserId.isEmpty) return;
    try {
      final rooms = await _repo.getRoomsForUser(_currentUserId);
      state = state.copyWith(rooms: rooms);
    } catch (e) {
      Log.e(_tag, 'Manual loadRooms failed', e);
    }
  }

  /// Accept an invitation to a room.
  Future<void> acceptInvite(String roomId) async {
    try {
      await _repo.acceptInvite(roomId);
      await loadRooms();
    } on AppException catch (e) {
      state = state.copyWith(error: e.message);
    } catch (e) {
      Log.e(_tag, 'acceptInvite failed', e);
    }
  }

  /// Get or create a room with [otherUserId].
  Future<RoomModel?> getOrCreateRoomModel(String otherUserId) async {
    if (_currentUserId.isEmpty) return null;

    state = state.copyWith(
      creatingRoomForUserId: otherUserId,
      clearError: true,
    );

    try {
      final roomId = await _repo.getOrCreateRoom(
        currentUserId: _currentUserId,
        otherUserId: otherUserId,
      );

      final room = await _repo.getRoomById(roomId, _currentUserId);
      await loadRooms();

      state = state.copyWith(clearCreating: true);
      Log.i(_tag, 'Room resolved: $roomId');
      return room;
    } on AppException catch (e) {
      state = state.copyWith(error: e.message, clearCreating: true);
      return null;
    } catch (e) {
      Log.e(_tag, 'getOrCreateRoom failed', e);
      state = state.copyWith(
        error: 'Failed to start chat.',
        clearCreating: true,
      );
      return null;
    }
  }

  /// Remove a room from the local list (e.g., after it's burned).
  void removeRoom(String roomId) {
    state = state.copyWith(
      rooms: state.rooms.where((r) => r.id != roomId).toList(),
    );
  }
}
