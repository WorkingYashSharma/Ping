import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../repositories/room_repository.dart';
import 'firebase_service.dart';

final ephemeralServiceProvider = Provider<EphemeralService>((ref) {
  return EphemeralService(
    ref.watch(realtimeDbProvider),
    ref.watch(roomRepositoryProvider),
  );
});

/// Manages the "room burning" logic.
///
/// If a room stays empty for > 60 seconds, it is automatically deleted.
/// A room is considered empty if NO participants are active in it
/// (e.g., both on home screen, app backgrounded, or app killed).
class EphemeralService {
  EphemeralService(this._rtdb, this._roomRepo);

  final FirebaseDatabase _rtdb;
  final RoomRepository _roomRepo;

  static const _tag = 'EphemeralService';
  static const _burnThreshold = Duration(seconds: 60);

  final Map<String, StreamSubscription> _subs = {};
  final Map<String, Timer> _timers = {};

  /// Start monitoring a set of rooms for emptiness.
  void watchRooms(List<String> roomIds) {
    // Remove subs for rooms no longer in the list
    final currentIds = _subs.keys.toSet();
    final newIds = roomIds.toSet();
    
    final toRemove = currentIds.difference(newIds);
    for (final id in toRemove) {
      _stopWatching(id);
    }

    for (final roomId in roomIds) {
      if (_subs.containsKey(roomId)) continue;

      Log.d(_tag, 'Started watching room $roomId for burn timer');
      final ref = _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId');
      
      // Force an initial check
      ref.get().then((snap) {
        _processRoomMeta(roomId, snap);
      }).catchError((e) {
        Log.e(_tag, 'Error getting initial meta for room $roomId', e);
      });

      _subs[roomId] = ref.onValue.listen((event) {
        _processRoomMeta(roomId, event.snapshot);
      }, onError: (e) {
        Log.e(_tag, 'Error watching room $roomId', e);
      });
    }
  }

  void _processRoomMeta(String roomId, DataSnapshot snapshot) {
    Log.d(_tag, 'Processing room meta for $roomId. Exists: ${snapshot.exists}');
    if (!snapshot.exists) {
      // If the metadata node doesn't exist at all, it's completely empty.
      // Cancel any existing timer first.
      _timers[roomId]?.cancel();
      _timers.remove(roomId);
      
      _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId/empty_at').set(ServerValue.timestamp);
      Log.i(_tag, '💤 EMPTY: Room $roomId metadata missing in RTDB. Starting burn clock.');
      return;
    }

    final data = snapshot.value as Map?;
    if (data == null) {
      Log.d(_tag, 'Room $roomId metadata exists but value is null/empty. Starting burn clock.');
      _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId/empty_at').set(ServerValue.timestamp);
      return;
    }

    final activeUsers = data['active_users'] as Map?;
    final activeCount = activeUsers?.length ?? 0;
    final hasActiveUsers = activeCount > 0;
    final emptyAtTimestamp = data['empty_at'] as int?;

    Log.d(_tag, 'Room $roomId: activeCount=$activeCount, emptyAt=$emptyAtTimestamp');

    if (hasActiveUsers) {
      if (_timers.containsKey(roomId)) {
        Log.d(_tag, '✅ ACTIVE: Room $roomId has $activeCount user(s). Cancelling burn timer.');
        _timers[roomId]?.cancel();
        _timers.remove(roomId);
      }
      
      if (emptyAtTimestamp != null) {
        // Room is active but has a stale empty_at. Clear it.
        _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId/empty_at').set(null);
        Log.d(_tag, '♻️ RESET: Stale empty_at cleared for room $roomId ($activeCount users present).');
      }
      return;
    }

    // No active users.
    if (emptyAtTimestamp == null) {
      // Room just became empty (e.g. last user left or crashed). 
      // Set the timestamp to start the burn clock for everyone.
      _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId/empty_at').set(ServerValue.timestamp);
      Log.i(_tag, '💤 EMPTY: Room $roomId is now completely empty. Starting 60s burn clock.');
      return;
    }

    // Room is empty and has a timestamp. Start/Update the local timer.
    Log.d(_tag, 'Room $roomId is empty. Empty since: $emptyAtTimestamp');
    _handleEmptyTimestamp(roomId, emptyAtTimestamp);
  }

  void _handleEmptyTimestamp(String roomId, int? timestamp) {
    _timers[roomId]?.cancel();
    _timers.remove(roomId);

    if (timestamp == null) {
      Log.d(_tag, '✅ ACTIVE: Room $roomId is now active. Burn timer cancelled.');
      return;
    }

    final emptyAt = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final now = DateTime.now();
    final elapsed = now.difference(emptyAt);

    if (elapsed >= _burnThreshold) {
      Log.i(_tag, '🔥 BURN: Room $roomId has been empty for ${elapsed.inSeconds}s. Threshold reached. Deleting now...');
      _roomRepo.burnRoom(roomId);
    } else {
      final remaining = _burnThreshold - elapsed;
      Log.i(_tag, '⏳ COUNTDOWN: Room $roomId is empty. Burning in ${remaining.inSeconds}s');
      _timers[roomId] = Timer(remaining, () {
        Log.i(_tag, '💣 BOOM: Burn timer expired for room $roomId. Executing deletion.');
        _roomRepo.burnRoom(roomId);
      });
    }
  }

  void _stopWatching(String roomId) {
    _subs[roomId]?.cancel();
    _subs.remove(roomId);
    _timers[roomId]?.cancel();
    _timers.remove(roomId);
    Log.d(_tag, 'Stopped watching room $roomId');
  }

  void dispose() {
    for (final sub in _subs.values) {
      sub.cancel();
    }
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _subs.clear();
    _timers.clear();
  }
}
