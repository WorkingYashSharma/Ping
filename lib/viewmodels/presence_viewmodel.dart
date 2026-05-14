import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ping/models/room_model.dart';
import 'package:ping/viewmodels/room_viewmodel.dart';

import '../core/utils/logger.dart';
import '../models/presence_model.dart';
import '../repositories/presence_repository.dart';
import '../services/presence_service.dart';
import '../services/firebase_service.dart';
import '../viewmodels/auth_viewmodel.dart';

// ── Providers ──

final presenceServiceProvider = Provider<PresenceService>((ref) {
  return PresenceService(ref.watch(realtimeDbProvider));
});

final presenceRepositoryProvider = Provider<PresenceRepository>((ref) {
  return PresenceRepository(ref.watch(realtimeDbProvider));
});

final presenceViewModelProvider =
    StateNotifierProvider<PresenceViewModel, PresenceState>((ref) {
      final currentUserId =
          ref.watch(authViewModelProvider).currentUser?.id ?? '';
      return PresenceViewModel(
        currentUserId: currentUserId,
        service: ref.watch(presenceServiceProvider),
        repository: ref.watch(presenceRepositoryProvider),
      );
    });

/// Provides presence for a specific user.
final presenceProvider = StreamProvider.family
    .autoDispose<PresenceModel?, String>((ref, userId) {
      if (userId.isEmpty) return Stream.value(null);
      return ref.watch(presenceRepositoryProvider).watchPresence(userId);
    });

/// Provides partner presence for a specific room.
/// Usage: ref.watch(partnerPresenceProvider('room-id'))
final partnerPresenceProvider = StreamProvider.family
    .autoDispose<PresenceModel?, String>((ref, roomId) {
      final currentUserId =
          ref.watch(authViewModelProvider).currentUser?.id ?? '';
      if (currentUserId.isEmpty) return Stream.value(null);

      final rooms = ref.watch(roomViewModelProvider).rooms;
      final room = rooms.firstWhere(
        (r) => r.id == roomId,
        orElse: () => RoomModel(id: roomId, createdAt: DateTime.now()),
      );

      final otherUserId = room.otherUserId;
      if (otherUserId == null || otherUserId.isEmpty) return Stream.value(null);

      return ref.watch(presenceRepositoryProvider).watchPresence(otherUserId);
    });

// ── State ──

@immutable
class PresenceState {
  const PresenceState({this.isRunning = false, this.activeRoomId});

  final bool isRunning;
  final String? activeRoomId;

  PresenceState copyWith({
    bool? isRunning,
    String? activeRoomId,
    bool clearRoom = false,
  }) {
    return PresenceState(
      isRunning: isRunning ?? this.isRunning,
      activeRoomId: clearRoom ? null : (activeRoomId ?? this.activeRoomId),
    );
  }
}

// ── ViewModel ──

class PresenceViewModel extends StateNotifier<PresenceState> {
  PresenceViewModel({
    required this.currentUserId,
    required PresenceService service,
    required PresenceRepository repository,
  }) : _service = service,
       _repository = repository,
       super(const PresenceState());

  final String currentUserId;
  final PresenceService _service;
  final PresenceRepository _repository;

  static const _tag = 'PresenceVM';

  /// Start presence tracking (call after login).
  void start() {
    if (currentUserId.isEmpty) return;
    _service.start(currentUserId);
    state = state.copyWith(isRunning: true);
    Log.i(_tag, 'Presence tracking started');
  }

  /// Stop presence tracking (call on sign out).
  void stop() {
    _service.stop();
    state = const PresenceState();
    Log.i(_tag, 'Presence tracking stopped');
  }

  /// Enter a chat room.
  void enterRoom(String roomId) {
    _service.enterRoom(roomId);
    state = state.copyWith(activeRoomId: roomId);
  }

  /// Leave the current chat room.
  void leaveRoom() {
    _service.leaveRoom();
    state = state.copyWith(clearRoom: true);
  }

  /// Fetch partner's presence for a room.
  Future<PresenceModel?> getPartnerPresence(String otherUserId) {
    return _repository.getPresence(otherUserId);
  }
}
