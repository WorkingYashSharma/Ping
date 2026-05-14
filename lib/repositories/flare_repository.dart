import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../models/flare_model.dart';
import '../services/firebase_service.dart';

final flareRepositoryProvider = Provider<FlareRepository>((ref) {
  return FlareRepository(
    ref.watch(realtimeDbProvider),
    ref.watch(firestoreProvider),
  );
});

/// Repository for Flare broadcast operations.
///
/// Uses Firebase Realtime Database for low-latency global broadcast.
/// Uses a transaction-based "catch" to ensure first-come-first-served.
class FlareRepository {
  FlareRepository(this._rtdb, this._firestore);

  final FirebaseDatabase _rtdb;
  final FirebaseFirestore _firestore;

  static const _tag = 'FlareRepo';
  static const _cooldownDuration = Duration(seconds: 0); // Disabled for testing

  DatabaseReference get _activeRef =>
      _rtdb.ref('${AppConstants.rtdbFlares}/active');

  DatabaseReference get _cooldownsRef =>
      _rtdb.ref('${AppConstants.rtdbFlares}/cooldowns');

  // ── Fire a Flare ──

  /// Broadcast a Flare to all active users.
  ///
  /// Returns the flare ID on success, null if cooldown is active.
  Future<String?> fireFlare({
    required String userId,
    required String message,
    required String color,
  }) async {
    try {
      // Check cooldown
      final canFire = await checkCooldown(userId);
      if (!canFire) {
        Log.w(_tag, 'User $userId is on cooldown. Cannot fire flare.');
        return null;
      }

      // Clean up any stale active flares from this user
      await _cleanupUserFlares(userId);

      // Create the flare
      final ref = _activeRef.push();
      final flareId = ref.key!;

      await ref.set({
        'sender_id': userId,
        'message': message,
        'color': color,
        'created_at': ServerValue.timestamp,
        'status': 'active',
        'caught_by': null,
        'room_id': null,
      });

      // Set cooldown
      await _cooldownsRef.child(userId).set(ServerValue.timestamp);

      Log.i(_tag, '🚀 Flare fired by $userId: "$message" (id: $flareId)');
      return flareId;
    } catch (e, stack) {
      Log.e(_tag, 'fireFlare failed', e, stack);
      return null;
    }
  }

  // ── Catch a Flare ──

  /// Attempt to catch an active Flare using a transaction.
  ///
  /// Returns the room ID if successfully caught, null if too slow.
  Future<String?> catchFlare({
    required String flareId,
    required String catcherId,
  }) async {
    try {
      final flareRef = _activeRef.child(flareId);

      // Use a transaction to ensure atomicity
      final result = await flareRef.runTransaction((currentData) {
        if (currentData == null) {
          return Transaction.abort();
        }

        final data = Map<String, dynamic>.from(currentData as Map);
        final status = data['status'] as String?;
        final senderId = data['sender_id'] as String?;

        // Can't catch your own flare
        if (senderId == catcherId) {
          return Transaction.abort();
        }

        // Can only catch active flares
        if (status != 'active') {
          return Transaction.abort();
        }

        // Claim it!
        data['status'] = 'caught';
        data['caught_by'] = catcherId;

        return Transaction.success(data);
      });

      if (!result.committed || result.snapshot.value == null) {
        Log.w(_tag, 'Flare $flareId catch failed — already caught or expired');
        return null;
      }

      // Transaction succeeded — create the Flash Room
      final flareData =
          Map<String, dynamic>.from(result.snapshot.value as Map);
      final senderId = flareData['sender_id'] as String;
      final flareMood = flareData['color'] as String? ?? '0xFFFF6B00';

      final roomId = await _createFlareRoom(
        senderId: senderId,
        catcherId: catcherId,
        flareColor: flareMood,
      );

      // Update flare with room ID
      await flareRef.update({'room_id': roomId});

      Log.i(_tag,
          '⚡ Flare $flareId caught by $catcherId! Room created: $roomId');
      return roomId;
    } catch (e, stack) {
      Log.e(_tag, 'catchFlare failed', e, stack);
      return null;
    }
  }

  // ── Watch Active Flares ──

  /// Watch for the latest active flare.
  ///
  /// Returns a stream that emits the current active flare (or null).
  /// Filters out expired flares automatically.
  Stream<FlareModel?> watchActiveFlare() {
    return _activeRef
        .orderByChild('status')
        .equalTo('active')
        .limitToLast(1)
        .onValue
        .map((event) {
      if (!event.snapshot.exists) return null;

      final data = event.snapshot.value as Map?;
      if (data == null || data.isEmpty) return null;

      // RTDB returns { pushId: { ...flareData } }
      final entry = data.entries.first;
      final flareId = entry.key as String;
      final flareData = Map<String, dynamic>.from(entry.value as Map);

      final flare = FlareModel.fromRtdb(flareId, flareData);

      // Auto-expire check
      if (flare.isExpired) {
        _expireFlare(flareId);
        return null;
      }

      return flare;
    });
  }

  /// Watch a specific flare (for the sender to track their broadcast).
  Stream<FlareModel?> watchFlare(String flareId) {
    return _activeRef.child(flareId).onValue.map((event) {
      if (!event.snapshot.exists) return null;

      final data = event.snapshot.value as Map?;
      if (data == null) return null;

      return FlareModel.fromRtdb(
          flareId, Map<String, dynamic>.from(data));
    });
  }

  // ── Expire / Cleanup ──

  /// Mark a flare as expired.
  Future<void> _expireFlare(String flareId) async {
    try {
      await _activeRef.child(flareId).update({'status': 'expired'});
      Log.i(_tag, '⏰ Flare $flareId expired');

      // Clean up after a short delay
      Future.delayed(const Duration(seconds: 5), () {
        _activeRef.child(flareId).remove();
      });
    } catch (e) {
      Log.w(_tag, 'Failed to expire flare $flareId: $e');
    }
  }

  /// Explicitly expire a flare (called by sender or timer).
  Future<void> expireFlare(String flareId) => _expireFlare(flareId);

  /// Clean up any stale active flares from a specific user.
  Future<void> _cleanupUserFlares(String userId) async {
    try {
      final snapshot = await _activeRef
          .orderByChild('sender_id')
          .equalTo(userId)
          .get();

      if (!snapshot.exists) return;

      final data = snapshot.value as Map?;
      if (data == null) return;

      for (final entry in data.entries) {
        await _activeRef.child(entry.key as String).remove();
      }
    } catch (e) {
      Log.w(_tag, 'Cleanup user flares failed: $e');
    }
  }

  /// Remove a flare entirely.
  Future<void> removeFlare(String flareId) async {
    try {
      await _activeRef.child(flareId).remove();
      Log.d(_tag, 'Removed flare $flareId');
    } catch (e) {
      Log.w(_tag, 'Failed to remove flare $flareId: $e');
    }
  }

  // ── Cooldown ──

  /// Check if a user can fire a flare (15-minute cooldown).
  Future<bool> checkCooldown(String userId) async {
    try {
      final snapshot = await _cooldownsRef.child(userId).get();
      if (!snapshot.exists) return true;

      final lastFired = snapshot.value as int? ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      final elapsed = now - lastFired;

      return elapsed >= _cooldownDuration.inMilliseconds;
    } catch (e) {
      Log.w(_tag, 'Cooldown check failed: $e');
      return true; // Allow on error
    }
  }

  /// Get remaining cooldown seconds for a user.
  Future<int> getCooldownRemaining(String userId) async {
    try {
      final snapshot = await _cooldownsRef.child(userId).get();
      if (!snapshot.exists) return 0;

      final lastFired = snapshot.value as int? ?? 0;
      final now = DateTime.now().millisecondsSinceEpoch;
      final elapsed = now - lastFired;
      final remaining =
          _cooldownDuration.inMilliseconds - elapsed;

      return remaining > 0 ? remaining ~/ 1000 : 0;
    } catch (e) {
      return 0;
    }
  }

  // ── Private: Create Flash Room ──

  /// Create a Flash Chat room between the flare sender and catcher.
  Future<String> _createFlareRoom({
    required String senderId,
    required String catcherId,
    required String flareColor,
  }) async {
    final participants = [senderId, catcherId]..sort();

    final names = [
      'Ghostly Panda', 'Shadow Fox', 'Neon Tiger', 'Silent Owl',
      'Mystic Cat', 'Cyber Wolf', 'Hidden Dragon', 'Masked Raven',
      'Quantum Koala', 'Invisible Shark', 'Pixelated Penguin', 'Cosmic Sloth',
      'Blazing Falcon', 'Electric Eel', 'Thunder Lynx', 'Midnight Viper',
    ]..shuffle();

    final roomDoc =
        _firestore.collection(AppConstants.collectionRooms).doc();
    final roomId = roomDoc.id;
    final expiresAt = DateTime.now().add(const Duration(seconds: 90));

    await roomDoc.set({
      'id': roomId,
      'participant_ids': participants,
      'is_anonymous': true,
      'is_flash': true,
      'is_flare': true, // Distinguishes flare-originated rooms
      'flash_expires_at': Timestamp.fromDate(expiresAt),
      'flash_mood': 'flare',
      'flash_verdict': {},
      'anonymous_identities': {
        senderId: names[0],
        catcherId: names[1],
      },
      'status': 'active',
      'created_at': FieldValue.serverTimestamp(),
      'last_message_at': null,
      'vibe': {
        senderId: {'color': flareColor},
        catcherId: {'color': flareColor},
      },
    });

    // 2. Initialize rooms_meta in RTDB to prevent EphemeralService from immediately burning it
    await _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId').set({
      'created_at': ServerValue.timestamp,
      'is_flare': true,
      // We don't set empty_at yet, let presence take over
    });

    Log.i(_tag, 'Flare room created: $roomId');
    return roomId;
  }
}
