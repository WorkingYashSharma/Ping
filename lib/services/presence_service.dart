
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/widgets.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';

/// Manages presence using Firebase Realtime Database.
///
/// Key advantage over Supabase: Firebase RTDB has native `.onDisconnect()`
/// which automatically marks the user as offline when the app is killed,
/// crashes, or loses network — no heartbeat timer needed!
///
/// Lifecycle:
/// 1. Call [start] when user logs in — sets up presence + onDisconnect.
/// 2. Call [enterRoom] / [leaveRoom] when navigating chats.
/// 3. Call [stop] on sign out.
class PresenceService with WidgetsBindingObserver {
  PresenceService(this._rtdb);

  final FirebaseDatabase _rtdb;

  static const _tag = 'PresenceService';

  String? _userId;
  String? _activeRoomId;
  bool _isActive = false;

  DatabaseReference _presenceRef(String userId) =>
      _rtdb.ref('${AppConstants.rtdbPresence}/$userId');

  DatabaseReference _roomMetaRef(String roomId) =>
      _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId');

  /// Start the presence system for the given user.
  void start(String userId) {
    _userId = userId;
    _isActive = true;

    WidgetsBinding.instance.addObserver(this);

    // Set up presence with onDisconnect handler.
    _setupPresence();

    Log.i(_tag, 'Presence started for $userId');
  }

  /// Stop the presence system (sign out).
  void stop() {
    if (_userId != null) {
      // Mark as inactive immediately.
      _presenceRef(_userId!).update({
        'is_active': false,
        'last_seen': ServerValue.timestamp,
      });
      // Cancel the onDisconnect handler.
      _presenceRef(_userId!).onDisconnect().cancel();
    }

    WidgetsBinding.instance.removeObserver(this);
    _userId = null;
    _activeRoomId = null;
    _isActive = false;

    Log.i(_tag, 'Presence stopped');
  }

  /// Mark user as active in a specific room.
  void enterRoom(String roomId) {
    if (_activeRoomId != null && _activeRoomId != roomId) {
      leaveRoom();
    }
    _activeRoomId = roomId;
    _isActive = true;
    
    // Ensure that when we disconnect, we remove ourselves from active users
    _roomMetaRef(roomId).child('active_users/$_userId').onDisconnect().remove();
    _roomMetaRef(roomId).child('empty_at').onDisconnect().set(ServerValue.timestamp);
    
    // Mark as active in this room now
    _roomMetaRef(roomId).update({
      'empty_at': null,
      'active_users/$_userId': true,
    });
    
    _updatePresence();
    Log.d(_tag, 'Entered room: $roomId');
  }

  /// Mark user as leaving a room.
  void leaveRoom() {
    if (_activeRoomId != null) {
      final roomId = _activeRoomId!;
      _roomMetaRef(roomId).child('active_users/$_userId').remove();
      _roomMetaRef(roomId).child('active_users/$_userId').onDisconnect().cancel();
      // We also cancel the empty_at onDisconnect because we are leaving cleanly.
      _roomMetaRef(roomId).child('empty_at').onDisconnect().cancel();
      Log.d(_tag, 'Removed from active users in room $roomId (left room)');
    }
    _activeRoomId = null;
    _isActive = true; // Still active in app, just not in a room.
    _updatePresence();
    Log.d(_tag, 'Left room');
  }

  // ── App Lifecycle ──

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _isActive = true;
        _setupPresence(); // Re-establish onDisconnect.
        _updatePresence(); // Re-add to room if in one.
        Log.d(_tag, 'App resumed → active');
        break;

      case AppLifecycleState.paused:
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
      case AppLifecycleState.hidden:
        _isActive = false;
        _updatePresence();
        Log.d(_tag, 'App backgrounded → inactive');
        break;
    }
  }

  // ── Presence Management ──

  void _setupPresence() {
    if (_userId == null) return;

    final ref = _presenceRef(_userId!);

    // Set current state.
    ref.set({
      'is_active': true,
      'last_seen': ServerValue.timestamp,
      'room_id': _activeRoomId,
      'updated_at': ServerValue.timestamp,
    });

    // Set up automatic offline on disconnect.
    // This fires when the client disconnects for ANY reason:
    // app killed, crash, network loss, etc.
    ref.onDisconnect().set({
      'is_active': false,
      'last_seen': ServerValue.timestamp,
      'room_id': null,
      'updated_at': ServerValue.timestamp,
    });
  }

  void _updatePresence() {
    if (_userId == null) return;

    _presenceRef(_userId!).update({
      'is_active': _isActive,
      'last_seen': ServerValue.timestamp,
      'room_id': _activeRoomId,
      'updated_at': ServerValue.timestamp,
    });

    if (_activeRoomId != null) {
      final roomRef = _roomMetaRef(_activeRoomId!);
      if (!_isActive) {
        // App backgrounded while in a room -> remove from active users
        roomRef.child('active_users/$_userId').remove();
        Log.d(_tag, 'Removed from active users in room $_activeRoomId (background)');
      } else {
        // App resumed while in a room -> add back to active users and clear empty_at
        roomRef.update({
          'empty_at': null,
          'active_users/$_userId': true,
        });
        Log.d(_tag, 'Added back to active users in room $_activeRoomId (resumed)');
      }
    }
  }

  // ── Standoff (Synchronized Reveal) Management ──

  /// Initiate a standoff reveal request.
  Future<void> initiateStandoff(String roomId) async {
    if (_userId == null) return;
    await _roomMetaRef(roomId).child('standoff').set({
      'active': true,
      'initiator_id': _userId,
      'status': 'pending',
      'progress': 0.0,
      'last_update': ServerValue.timestamp,
      'holding': {
        _userId!: false,
      }
    });
    Log.i(_tag, 'Standoff initiated in room $roomId');
  }

  /// Update the holding state for the current user.
  Future<void> updateStandoffHolding(String roomId, bool isHolding) async {
    if (_userId == null) return;
    await _roomMetaRef(roomId).child('standoff/holding/$_userId').set(isHolding);
  }

  /// Update the shared progress of the standoff.
  Future<void> updateStandoffProgress(String roomId, double progress) async {
    await _roomMetaRef(roomId).child('standoff').update({
      'progress': progress,
      'last_update': ServerValue.timestamp,
    });
  }

  /// Resolve the standoff (completed, declined, or cancelled).
  Future<void> resolveStandoff(String roomId, String status, {String? resolvedBy}) async {
    await _roomMetaRef(roomId).child('standoff').update({
      'active': false,
      'status': status,
      'last_update': ServerValue.timestamp,
      if (resolvedBy != null) 'resolved_by': resolvedBy,
    });

    // If completed, we reset the holding state for clean future use (unlikely but safe)
    if (status == 'completed') {
      await _roomMetaRef(roomId).child('standoff/holding').remove();
    }
  }
}
