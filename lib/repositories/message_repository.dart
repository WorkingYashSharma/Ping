import 'package:cloud_firestore/cloud_firestore.dart' hide Query;
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/logger.dart';
import '../models/message_model.dart';
import '../services/firebase_service.dart';

final messageRepositoryProvider = Provider<MessageRepository>((ref) {
  return MessageRepository(
    ref.watch(realtimeDbProvider),
    ref.watch(firestoreProvider),
  );
});

/// Repository for handling message persistence and pagination.
///
/// Uses Firebase Realtime Database for messages (low latency).
/// Updates Firestore room metadata for last message preview.
class MessageRepository {
  MessageRepository(this._rtdb, this._firestore);

  final FirebaseDatabase _rtdb;
  final FirebaseFirestore _firestore;

  static const _tag = 'MessageRepository';

  DatabaseReference _messagesRef(String roomId) =>
      _rtdb.ref('${AppConstants.rtdbMessages}/$roomId');

  /// Generate a unique push ID for a new message synchronously.
  String generateMessageId(String roomId) {
    return _messagesRef(roomId).push().key!;
  }

  /// Send a message to a room.
  Future<MessageModel> sendMessage(MessageModel message) async {
    try {
      final ref = _messagesRef(message.roomId).child(message.id);
      final messageData = {
        'id': message.id,
        'sender_id': message.senderId,
        'content': message.content,
        'type': message.type,
        'is_seen': false,
        'seen_at': null,
        'is_delivered': false,
        'delivered_at': null,
        'disappear_seconds': message.disappearSeconds,
        'created_at': ServerValue.timestamp,
        'reply_to_id': message.replyToId,
        'reply_to_content': message.replyToContent,
        'reply_to_sender_id': message.replyToSenderId,
        'is_edited': false,
      };

      await ref.set(messageData);

      // Update room metadata in Firestore for inbox preview.
      try {
        await _firestore
            .collection(AppConstants.collectionRooms)
            .doc(message.roomId)
            .update({
          'last_message_content': message.content,
          'last_message_at': FieldValue.serverTimestamp(),
        });
      } catch (e) {
        Log.w(_tag, 'Failed to update room metadata (might be burned): $e');
      }

      final confirmed = MessageModel(
        id: message.id,
        roomId: message.roomId,
        senderId: message.senderId,
        content: message.content,
        type: message.type,
        disappearSeconds: message.disappearSeconds,
        createdAt: DateTime.now(),
        status: MessageStatus.sent,
        replyToId: message.replyToId,
        replyToContent: message.replyToContent,
        replyToSenderId: message.replyToSenderId,
      );

      return confirmed;
    } catch (e, stack) {
      Log.e(_tag, 'sendMessage failed', e, stack);
      throw ApiException('Failed to send message.', e);
    }
  }

  /// Edit an existing message.
  Future<void> editMessage({
    required String roomId,
    required String messageId,
    required String newContent,
  }) async {
    try {
      await _messagesRef(roomId).child(messageId).update({
        'content': newContent,
        'is_edited': true,
      });

      // Also update Firestore preview if it was the last message.
      final roomDoc = await _firestore.collection(AppConstants.collectionRooms).doc(roomId).get();
      if (roomDoc.exists && roomDoc.data()?['last_message_content'] != null) {
        // This is a simple check; in a real app you'd verify it's the SAME message.
        // For now, we'll just update it to keep them in sync if possible.
        await roomDoc.reference.update({'last_message_content': newContent});
      }
    } catch (e, stack) {
      Log.e(_tag, 'editMessage failed', e, stack);
      throw ApiException('Failed to edit message.', e);
    }
  }

  /// Delete a message for everyone.
  Future<void> deleteMessage({
    required String roomId,
    required String messageId,
  }) async {
    try {
      await _messagesRef(roomId).child(messageId).remove();
    } catch (e, stack) {
      Log.e(_tag, 'deleteMessage failed', e, stack);
      throw ApiException('Failed to delete message.', e);
    }
  }

  /// Fetch messages for a room with cursor-based pagination.
  Future<List<MessageModel>> getMessages({
    required String roomId,
    DateTime? before,
    int limit = AppConstants.messagesPageSize,
  }) async {
    try {
      final path = '${AppConstants.rtdbMessages}/$roomId';
      Log.d(_tag, 'Querying RTDB path: $path with limit: $limit');
      
      // Use orderByKey() for reliable pagination since push IDs are chronological.
      Query query = _messagesRef(roomId).orderByKey();

      if (before != null) {
        // This is a bit tricky with orderByKey and timestamps. 
        // For pagination, we'll stick to created_at if provided, 
        // but for initial load, orderByKey is safer.
        query = _messagesRef(roomId).orderByChild('created_at');
        Log.d(_tag, 'Paginating before: ${before.toIso8601String()}');
        query = query.endBefore(before.millisecondsSinceEpoch);
      }

      query = query.limitToLast(limit);

      final snapshot = await query.get();
      Log.d(_tag, 'Fetched ${snapshot.children.length} messages from RTDB path: ${AppConstants.rtdbMessages}/$roomId');

      if (!snapshot.exists) {
        Log.d(_tag, 'No messages found in RTDB for room: $roomId');
        return [];
      }

      final data = snapshot.value as Map<dynamic, dynamic>;
      final messages = data.entries.map((entry) {
        final map = Map<String, dynamic>.from(entry.value as Map);
        map['id'] = entry.key;
        map['room_id'] = roomId;
        return MessageModel.fromJson(map);
      }).toList();

      // Sort newest-first as expected by the UI.
      messages.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      return messages;
    } catch (e, stack) {
      Log.e(_tag, 'getMessages failed', e, stack);
      throw ApiException('Failed to load messages.', e);
    }
  }

  /// Mark a message as seen.
  Future<void> markSeen(String roomId, String messageId) async {
    Log.d(_tag, 'Marking message as seen: $messageId in room: $roomId');
    try {
      await _messagesRef(roomId).child(messageId).update({
        'is_seen': true,
        'seen_at': ServerValue.timestamp,
        'is_delivered': true, // If it's seen, it must be delivered
      });

      // Update room metadata in Firestore to trigger home screen refresh (unread count)
      await _updateRoomMetadata(roomId);
    } catch (e, stack) {
      Log.e(_tag, 'markSeen failed', e, stack);
    }
  }

  /// Mark all unseen messages in a room as seen (for current user).
  Future<void> markAllSeen({
    required String roomId,
    required String currentUserId,
  }) async {
    Log.d(_tag, 'Marking all messages as seen in room: $roomId');
    try {
      final snapshot = await _messagesRef(roomId)
          .orderByChild('is_seen')
          .equalTo(false)
          .get();

      if (!snapshot.exists) {
        Log.d(_tag, 'No unseen messages found in room: $roomId');
        return;
      }

      final data = snapshot.value as Map<dynamic, dynamic>;
      final updates = <String, dynamic>{};

      for (final entry in data.entries) {
        final msg = entry.value as Map<dynamic, dynamic>;
        if (msg['sender_id'] != currentUserId) {
          updates['${entry.key}/is_seen'] = true;
          updates['${entry.key}/seen_at'] = ServerValue.timestamp;
          updates['${entry.key}/is_delivered'] = true;
        }
      }

      if (updates.isNotEmpty) {
        Log.d(_tag, 'Batch updating seen status for ${updates.length / 3} messages in room: $roomId');
        await _messagesRef(roomId).update(updates);
        
        // Update room metadata in Firestore to trigger home screen refresh
        await _updateRoomMetadata(roomId);
      } else {
        Log.d(_tag, 'No messages needed seen update in room: $roomId');
      }
    } catch (e, stack) {
      Log.e(_tag, 'markAllSeen failed', e, stack);
    }
  }

  /// Mark all undelivered messages in a room as delivered.
  Future<void> markAllDelivered({
    required String roomId,
    required String currentUserId,
  }) async {
    try {
      final snapshot = await _messagesRef(roomId)
          .orderByChild('is_delivered')
          .equalTo(false)
          .get();

      if (!snapshot.exists) return;

      final data = snapshot.value as Map<dynamic, dynamic>;
      final updates = <String, dynamic>{};

      for (final entry in data.entries) {
        final msg = entry.value as Map<dynamic, dynamic>;
        if (msg['sender_id'] != currentUserId) {
          updates['${entry.key}/is_delivered'] = true;
          updates['${entry.key}/delivered_at'] = ServerValue.timestamp;
        }
      }

      if (updates.isNotEmpty) {
        await _messagesRef(roomId).update(updates);
      }
    } catch (e, stack) {
      Log.e(_tag, 'markAllDelivered failed', e, stack);
    }
  }
  /// Helper to update room metadata in Firestore.
  Future<void> _updateRoomMetadata(String roomId) async {
    try {
      await _firestore
          .collection(AppConstants.collectionRooms)
          .doc(roomId)
          .update({
        'last_update_at': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      Log.w(_tag, 'Failed to update room metadata: $e');
    }
  }

  /// Toggle a reaction on a message.
  Future<void> toggleReaction({
    required String roomId,
    required String messageId,
    required String userId,
    required String emoji,
  }) async {
    try {
      final ref = _messagesRef(roomId).child(messageId).child('reactions').child(userId);
      final snapshot = await ref.get();
      
      if (snapshot.exists && snapshot.value == emoji) {
        // Remove reaction if same emoji
        await ref.remove();
        Log.d(_tag, 'Removed reaction $emoji from message $messageId');
      } else {
        // Set/Update reaction
        await ref.set(emoji);
        Log.d(_tag, 'Set reaction $emoji on message $messageId');
      }
    } catch (e, stack) {
      Log.e(_tag, 'toggleReaction failed', e, stack);
    }
  }
}
