import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/constants/app_constants.dart';
import '../core/utils/logger.dart';
import '../services/firebase_service.dart';

final anonymousRepositoryProvider = Provider<AnonymousRepository>((ref) {
  return AnonymousRepository(ref.watch(firestoreProvider));
});

class AnonymousRepository {
  AnonymousRepository(this._firestore);

  final FirebaseFirestore _firestore;
  static const _tag = 'AnonymousRepo';

  CollectionReference<Map<String, dynamic>> get _lobbyRef =>
      _firestore.collection(AppConstants.collectionAnonymousLobby);

  CollectionReference<Map<String, dynamic>> get _roomsRef =>
      _firestore.collection(AppConstants.collectionRooms);

  /// Join the lobby and try to find a match.
  /// Returns the roomId if matched immediately, or null if started searching.
  Future<String?> joinLobby(String userId) async {
    try {
      return await _firestore.runTransaction((transaction) async {
        // 1. Look for someone already searching
        final query = await _lobbyRef
            .where('status', isEqualTo: 'searching')
            .where(FieldPath.documentId, isNotEqualTo: userId)
            .limit(1)
            .get();

        if (query.docs.isNotEmpty) {
          final otherDoc = query.docs.first;
          final otherUserId = otherDoc.id;

          // 2. Found someone! Create a room.
          final participants = [userId, otherUserId]..sort();
          
          final names = [
            'Ghostly Panda', 'Shadow Fox', 'Neon Tiger', 'Silent Owl',
            'Mystic Cat', 'Cyber Wolf', 'Hidden Dragon', 'Masked Raven',
            'Quantum Koala', 'Invisible Shark', 'Pixelated Penguin', 'Cosmic Sloth'
          ]..shuffle();

          final identity1 = names[0];
          final identity2 = names[1];

          // Always create a new room for anonymous chats to prevent reusing old/ended rooms
          final roomDoc = _roomsRef.doc();
          final roomId = roomDoc.id;
          
          transaction.set(roomDoc, {
            'id': roomId,
            'participant_ids': participants,
            'is_anonymous': true,
            'anonymous_identities': {
              userId: identity1,
              otherUserId: identity2,
            },
            'status': 'active',
            'created_at': FieldValue.serverTimestamp(),
            'last_message_at': null,
          });

          // 3. Update other person's status to matched
          transaction.update(otherDoc.reference, {
            'status': 'matched',
            'room_id': roomId,
            'matched_at': FieldValue.serverTimestamp(),
          });

          Log.i(_tag, 'Matched with $otherUserId in room $roomId');
          return roomId;
        } else {
          // 4. No one found, add self to lobby
          transaction.set(_lobbyRef.doc(userId), {
            'status': 'searching',
            'created_at': FieldValue.serverTimestamp(),
            'room_id': null,
          });
          Log.i(_tag, 'Started searching...');
          return null;
        }
      });
    } catch (e, stack) {
      Log.e(_tag, 'joinLobby failed', e, stack);
      return null;
    }
  }

  /// Listen to the current user's lobby entry for matches.
  Stream<String?> watchMatch(String userId) {
    return _lobbyRef.doc(userId).snapshots().map((snapshot) {
      if (!snapshot.exists) return null;
      final data = snapshot.data();
      if (data?['status'] == 'matched') {
        return data?['room_id'] as String?;
      }
      return null;
    });
  }

  /// Remove user from lobby.
  Future<void> leaveLobby(String userId) async {
    try {
      await _lobbyRef.doc(userId).delete();
      Log.i(_tag, 'Left lobby');
    } catch (e) {
      Log.w(_tag, 'Failed to leave lobby: $e');
    }
  }
}
