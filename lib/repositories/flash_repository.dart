import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../services/firebase_service.dart';

final flashRepositoryProvider = Provider<FlashRepository>((ref) {
  return FlashRepository(
    ref.watch(firestoreProvider),
    ref.watch(realtimeDbProvider),
  );
});

class FlashRepository {
  FlashRepository(this._firestore, this._rtdb);

  final FirebaseFirestore _firestore;
  final FirebaseDatabase _rtdb;
  static const _tag = 'FlashRepo';

  CollectionReference<Map<String, dynamic>> get _lobbyRef =>
      _firestore.collection(AppConstants.collectionFlashLobby);

  CollectionReference<Map<String, dynamic>> get _roomsRef =>
      _firestore.collection(AppConstants.collectionRooms);

  /// Join the flash lobby. Returns roomId if matched immediately, null otherwise.
  Future<String?> joinFlashLobby(String userId, String mood) async {
    try {
      return await _firestore.runTransaction((transaction) async {
        // 1. Try to find a mood-matched user first
        var query = await _lobbyRef
            .where('status', isEqualTo: 'searching')
            .where('mood', isEqualTo: mood)
            .where(FieldPath.documentId, isNotEqualTo: userId)
            .limit(1)
            .get();

        // 2. Fallback: match with anyone if no mood match
        if (query.docs.isEmpty) {
          query = await _lobbyRef
              .where('status', isEqualTo: 'searching')
              .where(FieldPath.documentId, isNotEqualTo: userId)
              .limit(1)
              .get();
        }

        if (query.docs.isNotEmpty) {
          final otherDoc = query.docs.first;
          final otherUserId = otherDoc.id;
          final otherMood = otherDoc.data()['mood'] as String? ?? mood;

          // Create a flash room
          final participants = [userId, otherUserId]..sort();

          final names = [
            'Ghostly Panda', 'Shadow Fox', 'Neon Tiger', 'Silent Owl',
            'Mystic Cat', 'Cyber Wolf', 'Hidden Dragon', 'Masked Raven',
            'Quantum Koala', 'Invisible Shark', 'Pixelated Penguin', 'Cosmic Sloth',
            'Blazing Falcon', 'Electric Eel', 'Thunder Lynx', 'Midnight Viper',
          ]..shuffle();

          final roomDoc = _roomsRef.doc();
          final roomId = roomDoc.id;
          final expiresAt = DateTime.now().add(const Duration(seconds: 90));

          transaction.set(roomDoc, {
            'id': roomId,
            'participant_ids': participants,
            'is_anonymous': true,
            'is_flash': true,
            'flash_expires_at': Timestamp.fromDate(expiresAt),
            'flash_mood': mood,
            'flash_verdict': {},
            'anonymous_identities': {
              userId: names[0],
              otherUserId: names[1],
            },
            'status': 'active',
            'created_at': FieldValue.serverTimestamp(),
            'last_message_at': null,
            'vibe': {
              userId: {'color': _moodToColor(mood)},
              otherUserId: {'color': _moodToColor(otherMood)},
            },
          });

          // Update other user's lobby entry
          transaction.update(otherDoc.reference, {
            'status': 'matched',
            'room_id': roomId,
            'matched_at': FieldValue.serverTimestamp(),
          });

          Log.i(_tag, 'Flash matched with $otherUserId in room $roomId');
          return roomId;
        } else {
          // No match found, add self to lobby
          transaction.set(_lobbyRef.doc(userId), {
            'status': 'searching',
            'mood': mood,
            'created_at': FieldValue.serverTimestamp(),
            'room_id': null,
          });
          Log.i(_tag, 'Flash lobby: searching with mood=$mood');
          return null;
        }
      });
    } catch (e, stack) {
      Log.e(_tag, 'joinFlashLobby failed', e, stack);
      return null;
    }
  }

  /// Watch for flash match.
  Stream<String?> watchFlashMatch(String userId) {
    return _lobbyRef.doc(userId).snapshots().map((snapshot) {
      if (!snapshot.exists) return null;
      final data = snapshot.data();
      if (data?['status'] == 'matched') {
        return data?['room_id'] as String?;
      }
      return null;
    });
  }

  /// Leave the flash lobby.
  Future<void> leaveFlashLobby(String userId) async {
    try {
      await _lobbyRef.doc(userId).delete();
      Log.i(_tag, 'Left flash lobby');
    } catch (e) {
      Log.w(_tag, 'Failed to leave flash lobby: $e');
    }
  }

  /// Submit a verdict (keep or burn).
  Future<void> submitVerdict(String roomId, String userId, String verdict) async {
    Log.d(_tag, 'Submitting verdict "$verdict" for room $roomId by user $userId');
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;

        final data = snapshot.data()!;
        final verdicts = Map<String, dynamic>.from(data['flash_verdict'] ?? {});
        verdicts[userId] = verdict;

        final participantIds = List<String>.from(data['participant_ids'] ?? []);

        // Instant burn if anyone burns
        if (verdict == 'burn') {
          transaction.update(docRef, {
            'flash_verdict': verdicts,
            'status': 'ended',
            'ended_by': 'flash_burn',
          });
          Log.i(_tag, '🔥 Flash room $roomId BURNED instantly by $userId. Cleaning up messages...');
          return;
        }

        // Check if both have submitted (now we know both are 'keep')
        bool allSubmitted = true;
        for (final pId in participantIds) {
          if (verdicts[pId] == null) {
            allSubmitted = false;
            break;
          }
        }

        if (allSubmitted) {
          // We only reach here if all submitted and all are 'keep'
          // Convert to standard anonymous room
          transaction.update(docRef, {
            'flash_verdict': verdicts,
            'is_flash': false,
            'flash_expires_at': FieldValue.delete(),
            'flash_mood': FieldValue.delete(),
            // Keep is_anonymous: true, keep anonymous_identities
          });
          Log.i(_tag, '✨ Flash room $roomId KEPT! Both users submitted keep. Converting to anonymous room.');
        } else {
          // Just record the verdict
          transaction.update(docRef, {
            'flash_verdict': verdicts,
          });
          Log.d(_tag, 'Recorded verdict for $userId in room $roomId. Waiting for others...');
        }
      });

      // If we just burned the room, clear RTDB messages immediately
      if (verdict == 'burn') {
        await _rtdb.ref('${AppConstants.rtdbMessages}/$roomId').remove();
      }
    } catch (e, stack) {
      Log.e(_tag, 'submitVerdict failed', e, stack);
    }
  }

  /// Hard burn a flash room (delete from Firestore + RTDB).
  Future<void> burnFlashRoom(String roomId) async {
    try {
      // Delete messages from RTDB
      await _rtdb.ref('${AppConstants.rtdbMessages}/$roomId').remove();
      // Delete metadata from RTDB (stops EphemeralService tracking)
      await _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId').remove();
      // Delete room doc from Firestore
      await _roomsRef.doc(roomId).delete();
      Log.i(_tag, 'Flash room burned: $roomId');
    } catch (e, stack) {
      Log.e(_tag, 'burnFlashRoom failed', e, stack);
    }
  }

  /// End a flash chat session immediately (user leaving).
  Future<void> leaveChat(String roomId, String userId) async {
    try {
      await _roomsRef.doc(roomId).update({
        'status': 'ended',
        'ended_by': userId,
      });
      // Cleanup RTDB messages to ensure privacy
      await _rtdb.ref('${AppConstants.rtdbMessages}/$roomId').remove();
    } catch (e) {
      Log.e(_tag, 'leaveChat failed', e);
    }
  }


  /// Map mood names to hex color values.
  static String _moodToColor(String mood) {
    switch (mood.toLowerCase()) {
      case 'chill':
        return '0xFF74B9FF';
      case 'fire':
        return '0xFFFF6B6B';
      case 'zen':
        return '0xFF00D68F';
      case 'hype':
        return '0xFFFF6B00';
      case 'mysterious':
        return '0xFFA29BFE';
      default:
        return '0xFFFFB800';
    }
  }
}
