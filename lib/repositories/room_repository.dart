import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';
import '../models/room_model.dart';

import '../services/firebase_service.dart';

final roomRepositoryProvider = Provider<RoomRepository>((ref) {
  return RoomRepository(
    ref.watch(firestoreProvider),
    ref.watch(realtimeDbProvider),
  );
});

/// Repository for room operations.
///
/// Key invariant: each 1:1 pair can have at most ONE room.
class RoomRepository {
  RoomRepository(this._firestore, this._rtdb);

  final FirebaseFirestore _firestore;
  final FirebaseDatabase _rtdb;

  static const _tag = 'RoomRepository';

  CollectionReference<Map<String, dynamic>> get _roomsRef =>
      _firestore.collection(AppConstants.collectionRooms);

  CollectionReference<Map<String, dynamic>> get _usersRef =>
      _firestore.collection(AppConstants.collectionUsers);

  /// Get or create a 1:1 room between the current user and [otherUserId].
  ///
  /// If a room already exists → returns its ID.
  /// If not → creates one with status 'pending'.
  Future<String> getOrCreateRoom({
    required String currentUserId,
    required String otherUserId,
  }) async {
    if (currentUserId == otherUserId) {
      throw const ForbiddenException('Cannot create a room with yourself.');
    }

    try {
      // Check if a room already exists between these two users.
      // We store participants sorted so the query is deterministic.
      final participants = [currentUserId, otherUserId]..sort();

      final existing = await _roomsRef
          .where('participant_ids', isEqualTo: participants)
          .limit(2) // We might have 1 normal and 1 anon
          .get();

      // Find a normal room (where is_anonymous is false or null)
      final normalRooms = existing.docs.where((d) {
        final data = d.data();
        return data['is_anonymous'] != true;
      }).toList();

      if (normalRooms.isNotEmpty) {
        final roomId = normalRooms.first.id;
        Log.i(_tag, 'Room found: $roomId');
        return roomId;
      }

      // Create new room with pending status.
      final docRef = await _roomsRef.add({
        'participant_ids': participants,
        'participants': {
          currentUserId: true,
          otherUserId: true,
        },
        'sender_id': currentUserId,
        'status': 'active',
        'created_at': FieldValue.serverTimestamp(),
        'last_message_content': null,
        'last_message_at': null,
      });

      Log.i(_tag, 'Room created: ${docRef.id}');
      return docRef.id;
    } catch (e, stack) {
      Log.e(_tag, 'getOrCreateRoom failed', e, stack);
      if (e is AppException) rethrow;
      throw ApiException('Failed to start chat. Please try again.', e);
    }
  }

  /// Fetch all rooms the current user is part of.
  Future<List<RoomModel>> getRoomsForUser(String userId) async {
    try {
      final snapshot = await _roomsRef
          .where('participant_ids', arrayContains: userId)
          .get();

      return _processRoomsSnapshot(snapshot, userId);
    } catch (e, stack) {
      Log.e(_tag, 'getRoomsForUser failed', e, stack);
      throw ApiException('Failed to load rooms. Please try again.', e);
    }
  }

  /// Watch all rooms the current user is part of in real-time.
  Stream<List<RoomModel>> watchRoomsForUser(String userId) {
    return _roomsRef
        .where('participant_ids', arrayContains: userId)
        .snapshots()
        .asyncMap((snapshot) => _processRoomsSnapshot(snapshot, userId));
  }

  /// Watch ALL room IDs for a user, including flash and empty rooms.
  /// Used for ephemeral "burn" monitoring.
  Stream<List<String>> watchAllRoomIdsForUser(String userId) {
    return _roomsRef
        .where('participant_ids', arrayContains: userId)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((doc) => doc.id).toList());
  }

  /// Internal helper to process a snapshot of room documents and perform joins.
  Future<List<RoomModel>> _processRoomsSnapshot(
    QuerySnapshot<Map<String, dynamic>> snapshot,
    String userId,
  ) async {
    final rooms = <RoomModel>[];

    for (final doc in snapshot.docs) {
      final data = doc.data();
      data['id'] = doc.id;

      // Only show rooms that have at least one message, UNLESS it is anonymous.
      // Anonymous rooms should show up immediately after matching.
      // Flash rooms are never shown on the home screen.
      if (data['is_flash'] == true) continue;
      if (data['last_message_at'] == null && data['is_anonymous'] != true) {
        continue;
      }

      // Find the other participant's ID.
      final participantIds = List<String>.from(data['participant_ids'] ?? []);
      final otherUserId = participantIds.firstWhere(
        (id) => id != userId,
        orElse: () => '',
      );

      // Handle Anonymous Identity
      if (data['is_anonymous'] == true) {
        final identities = Map<String, dynamic>.from(data['anonymous_identities'] ?? {});
        final otherIdentity = identities[otherUserId] as String? ?? 'Anonymous';
        data['anonymous_name'] = otherIdentity;
        data['anonymous_avatar'] = otherIdentity.isNotEmpty ? otherIdentity[0] : '?';
        data['other_user_id'] = otherUserId;
      } else if (otherUserId.isNotEmpty) {
        // Fetch other user's profile for normal rooms.
        try {
          final userDoc = await _usersRef.doc(otherUserId).get();
          if (userDoc.exists) {
            final userData = userDoc.data()!;
            data['other_user_id'] = otherUserId;
            data['other_username'] = userData['username'];
            data['other_display_name'] = userData['display_name'];
            data['other_avatar_url'] = userData['avatar_url'];
          }
        } catch (e) {
          Log.w(_tag, 'Failed to fetch other user profile: $e');
        }
      }

      // Count unread messages from RTDB.
      try {
        final messagesSnap = await _rtdb
            .ref('${AppConstants.rtdbMessages}/${doc.id}')
            .orderByChild('is_seen')
            .equalTo(false)
            .get();

        int unread = 0;
        if (messagesSnap.exists) {
          final dataMap = messagesSnap.value as Map<dynamic, dynamic>;
          unread = dataMap.values
              .where((m) => m is Map && m['sender_id'] != userId)
              .length;
        }
        data['unread_count'] = unread;
      } catch (e) {
        data['unread_count'] = 0;
      }

      rooms.add(RoomModel.fromFirestore(data));
    }

    // Sort locally to avoid needing a composite index in Firestore
    rooms.sort((a, b) {
      final aTime = a.lastMessageAt ?? a.createdAt;
      final bTime = b.lastMessageAt ?? b.createdAt;
      return bTime.compareTo(aTime);
    });

    return rooms;
  }

  /// Accept an invitation to a room.
  Future<void> acceptInvite(String roomId) async {
    try {
      await _roomsRef.doc(roomId).update({'status': 'active'});
      Log.i(_tag, 'Invite accepted: $roomId');
    } catch (e, stack) {
      Log.e(_tag, 'acceptInvite failed', e, stack);
      throw ApiException('Failed to accept invite.', e);
    }
  }

  /// Fetch a single room by ID.
  Future<RoomModel?> getRoomById(String roomId, [String? currentUserId]) async {
    try {
      final doc = await _roomsRef.doc(roomId).get();
      if (!doc.exists) return null;

      final data = doc.data()!;
      data['id'] = doc.id;

      // Map anonymous identity if needed.
      if (data['is_anonymous'] == true && currentUserId != null) {
        final participantIds = List<String>.from(data['participant_ids'] ?? []);
        final otherUserId = participantIds.firstWhere(
          (id) => id != currentUserId,
          orElse: () => '',
        );
        
        final identities = Map<String, dynamic>.from(data['anonymous_identities'] ?? {});
        final otherIdentity = identities[otherUserId] as String? ?? 'Anonymous';
        data['anonymous_name'] = otherIdentity;
        data['anonymous_avatar'] = otherIdentity.isNotEmpty ? otherIdentity[0] : '?';
        data['other_user_id'] = otherUserId;
      }

      return RoomModel.fromFirestore(data);
    } catch (e, stack) {
      Log.e(_tag, 'getRoomById failed', e, stack);
      return null;
    }
  }

  /// Mark a room as ended and perform a hard burn (delete from Firestore and RTDB).
  Future<void> endRoom(String roomId, String userId) async {
    try {
      // 1. Mark as ended first (so other user gets a split-second chance to see the status update)
      await _roomsRef.doc(roomId).update({
        'status': 'ended',
        'ended_by': userId,
      });
      
      Log.i(_tag, 'Room marked as ended: $roomId by $userId. Proceeding to hard burn...');
      
      // 2. Wait slightly for propagation
      await Future.delayed(const Duration(milliseconds: 500));
      
      // 3. Perform hard burn
      await burnRoom(roomId);
    } catch (e, stack) {
      Log.e(_tag, 'endRoom failed', e, stack);
    }
  }

  /// Delete a room and its messages (hard burn).
  Future<void> burnRoom(String roomId) async {
    try {
      // Delete messages from RTDB
      await _rtdb.ref('${AppConstants.rtdbMessages}/$roomId').remove();
      // Delete metadata from RTDB
      await _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId').remove();
      // Delete room doc from Firestore
      await _roomsRef.doc(roomId).delete();
      Log.i(_tag, 'Room burned (deleted): $roomId');
    } catch (e, stack) {
      Log.e(_tag, 'burnRoom failed', e, stack);
    }
  }

  /// Request to reveal identity in an anonymous chat.
  /// If both users request, it automatically removes anonymity.
  Future<void> requestIdentityReveal(String roomId, String userId) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        
        final data = snapshot.data()!;
        if (data['is_anonymous'] != true) return; // Already revealed or normal

        final revealRequests = Map<String, dynamic>.from(data['reveal_requests'] ?? {});
        revealRequests[userId] = true;
        
        final participantIds = List<String>.from(data['participant_ids'] ?? []);
        
        // Check if all participants (usually 2) have requested
        bool allRequested = true;
        for (final pId in participantIds) {
          if (revealRequests[pId] != true) {
            allRequested = false;
            break;
          }
        }
        
        if (allRequested) {
          // Reveal identity!
          transaction.update(docRef, {
            'reveal_requests': revealRequests,
            'is_anonymous': false,
          });
          Log.i(_tag, 'Identities revealed in room $roomId');
        } else {
          // Just record the request
          transaction.update(docRef, {
            'reveal_requests': revealRequests,
          });
        }
      });
    } catch (e, stack) {
      Log.e(_tag, 'requestIdentityReveal failed', e, stack);
      throw ApiException('Failed to process reveal request.', e);
    }
  }

  /// Decline to reveal identity in an anonymous chat.
  Future<void> declineIdentityReveal(String roomId, String userId) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        
        final data = snapshot.data()!;
        if (data['is_anonymous'] != true) return; // Already revealed or normal

        final revealRequests = Map<String, dynamic>.from(data['reveal_requests'] ?? {});
        revealRequests[userId] = false;
        
        transaction.update(docRef, {
          'reveal_requests': revealRequests,
        });
      });
      Log.i(_tag, 'Identity reveal declined in room $roomId by $userId');
    } catch (e, stack) {
      Log.e(_tag, 'declineIdentityReveal failed', e, stack);
    }
  }

  /// Forcefully reveal identities in an anonymous chat (e.g. after a successful standoff).
  Future<void> forceRevealIdentity(String roomId) async {
    try {
      await _roomsRef.doc(roomId).update({
        'is_anonymous': false,
      });
      Log.i(_tag, 'Identities revealed via force in room $roomId');
    } catch (e, stack) {
      Log.e(_tag, 'forceRevealIdentity failed', e, stack);
    }
  }

  /// Request to export chat (save chat or screenshot).
  Future<void> requestChatExport(String roomId, String userId, {required bool isScreenshot}) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      final field = isScreenshot ? 'screenshot_requests' : 'save_chat_requests';
      
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        
        final data = snapshot.data()!;
        final requests = Map<String, dynamic>.from(data[field] ?? {});
        requests[userId] = 'pending';
        
        transaction.update(docRef, {
          field: requests,
        });
      });
      Log.i(_tag, 'Requested export ($field) in room $roomId by $userId');
    } catch (e, stack) {
      Log.e(_tag, 'requestChatExport failed', e, stack);
      throw ApiException('Failed to request chat export.', e);
    }
  }

  /// Respond to an export request.
  Future<void> respondToChatExport(String roomId, String requesterId, bool isAccepted, {required bool isScreenshot}) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      final mapField = isScreenshot ? 'screenshot_requests' : 'save_chat_requests';
      final allowedField = isScreenshot ? 'is_screenshot_allowed' : 'is_save_chat_allowed';
      
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        
        final data = snapshot.data()!;
        final requests = Map<String, dynamic>.from(data[mapField] ?? {});
        requests[requesterId] = isAccepted ? 'accepted' : 'rejected';
        
        if (isAccepted) {
          transaction.update(docRef, {
            mapField: requests,
            allowedField: true, // Persist permission for this chat
          });
        } else {
          transaction.update(docRef, {
            mapField: requests,
          });
        }
      });
      Log.i(_tag, 'Responded to export ($mapField) in room $roomId by $requesterId: $isAccepted');
    } catch (e, stack) {
      Log.e(_tag, 'respondToChatExport failed', e, stack);
      throw ApiException('Failed to respond to chat export request.', e);
    }
  }

  /// Reset the export request status so it doesn't trigger again.
  Future<void> resetChatExportRequest(String roomId, String userId, {required bool isScreenshot}) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      final field = isScreenshot ? 'screenshot_requests' : 'save_chat_requests';
      
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        
        final data = snapshot.data()!;
        final requests = Map<String, dynamic>.from(data[field] ?? {});
        requests.remove(userId);
        
        transaction.update(docRef, {
          field: requests,
        });
      });
      Log.i(_tag, 'Reset export request ($field) in room $roomId by $userId');
    } catch (e, stack) {
      Log.e(_tag, 'resetChatExportRequest failed', e, stack);
    }
  }

  /// Stream of rooms for real-time invite detection.
  Stream<QuerySnapshot<Map<String, dynamic>>> watchPendingInvites(String userId) {
    return _roomsRef
        .where('participant_ids', arrayContains: userId)
        .where('status', isEqualTo: 'pending')
        .snapshots();
  }

  /// Watch a single room.
  Stream<DocumentSnapshot<Map<String, dynamic>>> watchRoom(String roomId) {
    return _roomsRef.doc(roomId).snapshots();
  }
  // ── Secret Hints (Ask a Secret) ──

  Future<void> requestSecretHint(String roomId, String requesterId) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        final data = snapshot.data()!;
        final hints = Map<String, dynamic>.from(data['secret_hints'] ?? {});
        hints[requesterId] = {'status': 'requested'};
        transaction.update(docRef, {'secret_hints': hints});
      });
      Log.i(_tag, 'Requested secret hint in room $roomId by $requesterId');
    } catch (e, stack) {
      Log.e(_tag, 'requestSecretHint failed', e, stack);
      throw ApiException('Failed to request secret hint.', e);
    }
  }

  Future<void> respondToSecretHintRequest(String roomId, String requesterId, bool approved) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        final data = snapshot.data()!;
        final hints = Map<String, dynamic>.from(data['secret_hints'] ?? {});
        if (hints[requesterId] != null) {
          hints[requesterId]['status'] = approved ? 'approved' : 'declined';
          transaction.update(docRef, {'secret_hints': hints});
        }
      });
    } catch (e, stack) {
      Log.e(_tag, 'respondToSecretHintRequest failed', e, stack);
    }
  }

  Future<void> sendSecretQuestion(String roomId, String requesterId, String question) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        final data = snapshot.data()!;
        final hints = Map<String, dynamic>.from(data['secret_hints'] ?? {});
        if (hints[requesterId] != null) {
          hints[requesterId]['status'] = 'asked';
          hints[requesterId]['question'] = question;
          transaction.update(docRef, {'secret_hints': hints});
        }
      });
    } catch (e, stack) {
      Log.e(_tag, 'sendSecretQuestion failed', e, stack);
    }
  }

  Future<void> sendSecretAnswer(String roomId, String requesterId, String answer) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        final data = snapshot.data()!;
        final hints = Map<String, dynamic>.from(data['secret_hints'] ?? {});
        if (hints[requesterId] != null) {
          hints[requesterId]['status'] = 'answered';
          hints[requesterId]['answer'] = answer;
          transaction.update(docRef, {'secret_hints': hints});
        }
      });
    } catch (e, stack) {
      Log.e(_tag, 'sendSecretAnswer failed', e, stack);
    }
  }

  Future<void> resetSecretHint(String roomId, String requesterId) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        final data = snapshot.data()!;
        final hints = Map<String, dynamic>.from(data['secret_hints'] ?? {});
        hints.remove(requesterId);
        transaction.update(docRef, {'secret_hints': hints});
      });
    } catch (e, stack) {
      Log.e(_tag, 'resetSecretHint failed', e, stack);
    }
  }

  // ── Vibe Check (Mood Blend & Pulse) ──

  Future<void> updateVibeColor(String roomId, String userId, String colorHex) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        final data = snapshot.data()!;
        final vibe = Map<String, dynamic>.from(data['vibe'] ?? {});
        final userVibe = Map<String, dynamic>.from(vibe[userId] ?? {});
        userVibe['color'] = colorHex;
        vibe[userId] = userVibe;
        transaction.update(docRef, {'vibe': vibe});
      });
    } catch (e, stack) {
      Log.e(_tag, 'updateVibeColor failed', e, stack);
    }
  }

  Future<void> setPulse(String roomId, String userId, bool isActive) async {
    try {
      final docRef = _roomsRef.doc(roomId);
      await _firestore.runTransaction((transaction) async {
        final snapshot = await transaction.get(docRef);
        if (!snapshot.exists) return;
        final data = snapshot.data()!;
        final vibe = Map<String, dynamic>.from(data['vibe'] ?? {});
        final userVibe = Map<String, dynamic>.from(vibe[userId] ?? {});
        userVibe['is_pulsing'] = isActive;
        vibe[userId] = userVibe;
        transaction.update(docRef, {'vibe': vibe});
      });
    } catch (e, stack) {
      Log.e(_tag, 'setPulse failed', e, stack);
    }
  }

  /// Watch the standoff (synchronized reveal) node for a room in RTDB.
  Stream<Map<String, dynamic>> watchStandoff(String roomId) {
    return _rtdb.ref('${AppConstants.rtdbRoomsMeta}/$roomId/standoff').onValue.map((event) {
      final data = event.snapshot.value as Map?;
      if (data == null) return {};
      return Map<String, dynamic>.from(data);
    });
  }
}
